import Foundation
import simd

/// Reads scenes and libraries that a user saved with Bryce 4 (.br4, .obp, .mat).
/// The layout was worked out from the files themselves.
public struct LegacyImport {
    public private(set) var scene = Scene(), materials: [Material] = [], notes: [String] = []
    /// One unit of a Bryce file in Talus units.
    static let unit: Float = 10

    public enum Failure: LocalizedError {
        case notLegacy, empty
        public var errorDescription: String? {
            switch self {
            case .notLegacy: "This is not a Bryce 4 file."
            case .empty: "No objects, terrains or materials were found in this file."
            }
        }
    }

    public init(_ data: Data) throws {
        guard data.starts(with: Data("CCmF".utf8)), data.count > 0x2a0 else { throw Failure.notLegacy }
        for r in LegacyRecord.all(in: Bytes(data)) { read(r) }
        for i in scene.objects.indices { Self.finish(&scene.objects[i]) }
        nameMaterials()
        guard !scene.objects.isEmpty || !materials.isEmpty else { throw Failure.empty }
        notes = summary
    }

    // MARK: Reading, record by record

    // A material comes before its object, and children come before the list that groups them.
    private var textureColors: [V3]?, material: Material?
    private var waiting: [UUID] = []
    /// The entry of a library that the next name record belongs to.
    private var unnamed: UUID?
    private var libraryNames: [String] = []
    private var unreadable = 0, approximated = 0, pathsWithoutCurve = 0

    private static let nameSize = 321, cameraSize = 808

    private mutating func read(_ r: LegacyRecord) {
        if r.size == Self.nameSize { return readName(r) }
        if let list = ChildList(r) { return group(list) }
        guard let r = r.ordered(where: { $0.int(0x10) == 1 }) else { return }
        let name = r.name(0x14)
        switch (r.size, name) {
        case (LegacyMaterial.textureSize, _): textureColors = textureColors ?? LegacyMaterial.textureColors(r)
        case (LegacyMaterial.size, _): readMaterial(r, name)
        case (_, "sunlight"): readSun(r)
        case (Self.cameraSize, "perspective"): readCamera(r)
        case (Self.cameraSize, _): break
        default: if let shape = LegacyShape(r, name: name) { add(shape) }
        }
    }
    private mutating func readName(_ r: LegacyRecord) {
        let name = r.name(12, 64)
        libraryNames.append(name)
        if let id = unnamed, !name.isEmpty { scene[id]?.name = name }
        unnamed = nil
    }
    private mutating func readMaterial(_ r: LegacyRecord, _ name: String) {
        let m = LegacyMaterial.read(r, name: name, colors: textureColors)
        if textureColors != nil { approximated += 1 }
        textureColors = nil
        material = m
        materials.append(m)
    }
    private mutating func readSun(_ r: LegacyRecord) {
        let d = r.doubles3(0x368)
        guard length(d) > 0.5, length(d) < 2 else { return }
        let sun = normalize(d)
        scene.sky.v.altitude = asin(sun.y) / deg
        scene.sky.v.azimuth = atan2(sun.x, sun.z) / deg
    }
    private mutating func readCamera(_ r: LegacyRecord) {
        let forward = r.doubles3(0x1b8), up = r.doubles3(0x1a0)
        guard length(forward) > 0.5 else { return }
        scene.camera.v.pos = r.doubles3(0x1d0) * Self.unit
        scene.camera.look(at: scene.camera.v.pos + forward)
        let right = simd_quatf(angle: scene.camera.v.yaw * deg, axis: V3(0, 1, 0)).act(V3(1, 0, 0))
        scene.camera.v.bank = asin(max(-1, min(1, -dot(up, right)))) / deg
        let fov = r.double(0x2e0)
        if fov > 0.02, fov < 3 { scene.camera.v.fov = fov / deg }
    }

    private mutating func add(_ s: LegacyShape) {
        var o = Object(.cube, s.name.isEmpty ? "Object" : s.name)
        o.material = material ?? Material("Imported")
        material = nil
        textureColors = nil
        o.boolean = s.boolean
        o.xf = Xform(s.world)
        guard fill(&o, with: s) else {
            unreadable += 1
            return
        }
        if s.name.lowercased().hasPrefix("group") { o.kind = .group }
        if waiting.isEmpty { unnamed = o.id }
        scene.objects.append(o)
        waiting.append(o.id)
    }
    /// Meshes and terrains already span their whole box, so they are halved here: `finish` doubles every shape.
    private mutating func fill(_ o: inout Object, with s: LegacyShape) -> Bool {
        switch s.body {
        case .unreadable: return false
        case .light(let l): (o.kind, o.light) = (.light, l)
        case .mesh(var m):
            let fit = m.normalizeToUnitBox(), id = UUID()
            scene.meshes[id] = m
            (o.kind, o.mesh, o.xf) = (.mesh, id, Xform(s.world * fit.matrix))
            o.xf.scale /= 2
        case .terrain(let t):
            (o.kind, o.terrain) = (.terrain, t)
            o.xf.scale /= 2
        case .path(let points): (o.kind, o.points) = (.path, points)
        case .pathWithoutCurve:
            (o.kind, o.points) = (.path, [V3(0, 0, 0), V3(0, 0, 1)])
            pathsWithoutCurve += 1
        case .primitive(let kind): kind.apply(to: &o)
        }
        return true
    }

    /// Lists the children of a group, or of the whole scene when a camera is among them.
    private struct ChildList {
        let kinds: [String], isScene: Bool

        init?(_ r: LegacyRecord) {
            func tags(_ r: LegacyRecord, _ o: Int) -> [String] { (0..<r.int(20)).map { r.tag(o + $0 * 16) } }
            let known: Set = ["3dob", "lght", "camr"]
            let list = r.ordered {
                let count = $0.int(20)
                return $0.int(12) == 1 && count > 0 && (12..<32).contains($0.size - count * 16)
                    && known.isSuperset(of: tags($0, 24))
            }
            guard let list else { return nil }
            let classes = tags(list, 24)
            isScene = classes.contains("camr")
            kinds = zip(classes, tags(list, 28)).filter { $0.0 != "camr" }.map(\.1)
        }
    }
    private mutating func group(_ list: ChildList) {
        guard list.kinds.count <= waiting.count else { return }
        let children = waiting.suffix(list.kinds.count)
        waiting.removeLast(list.kinds.count)
        for (id, code) in zip(children, list.kinds) {
            if let i = scene.index(id) { LegacyKind(code: code)?.apply(to: &scene.objects[i]) }
        }
        guard !list.isScene, let parent = waiting.last else { return }
        scene[parent]?.kind = .group
        for id in children { scene[id]?.parent = parent }
    }

    // MARK: Finishing

    /// Bryce shapes run from -1 to 1 and Talus shapes from -0.5 to 0.5. Only top objects need the change of unit.
    private static func finish(_ o: inout Object) {
        let toTalus = o.parent == nil ? unit : 1, keepsSize = o.kind == .group || o.kind == .path
        o.xf.pos *= toTalus
        o.xf.scale *= keepsSize ? toTalus : toTalus * 2
        if o.kind == .plane { o.xf.scale = V3(1, 1, 1) }
        o.xf.scale.replace(with: 1e-3, where: abs(o.xf.scale) .< 1e-6)
        if o.name == "Object" { o.name = o.kind.rawValue.capitalized }
    }
    private mutating func nameMaterials() {
        guard libraryNames.count == materials.count else { return }
        for (i, name) in libraryNames.enumerated() where !name.isEmpty { materials[i].name = name }
    }
    private var summary: [String] {
        var s: [String] = []
        if approximated > 0 {
            s.append(
                "\(approximated) materials use layered textures. Their colours and channel values were read; "
                    + "the pattern itself is approximated.")
        }
        if unreadable > 0 { s.append("\(unreadable) objects could not be read and were skipped.") }
        if pathsWithoutCurve > 0 { s.append("\(pathsWithoutCurve) motion paths were placed without their curve.") }
        s.append(
            "Sun direction, camera, objects, groups, booleans, meshes and terrains were read. "
                + "Other sky settings and animation were not.")
        return s
    }
}
