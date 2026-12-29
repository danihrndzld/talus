import Foundation
import simd

/// Reads scenes and libraries a user saved with Bryce 4 (.br4 .obp .mat). The layout was worked out from the files themselves:
/// records are `size+12, size, flag, payload`; payloads use the byte order of the computer that saved them.
public struct LegacyImport {
    public var scene = Scene(), materials: [Material] = [], notes: [String] = []
    static let unit: Float = 10  // one file unit in Talus units

    struct Reader {
        let d: [UInt8]; var big: Bool
        func u32(_ o: Int) -> UInt32 {
            guard o >= 0, o + 4 <= d.count else { return 0 };
            let v = UInt32(d[o]) << 24 | UInt32(d[o + 1]) << 16 | UInt32(d[o + 2]) << 8 | UInt32(d[o + 3]);
            return big ? v : v.byteSwapped
        }
        func u16(_ o: Int) -> UInt16 {
            guard o >= 0, o + 2 <= d.count else { return 0 }; let v = UInt16(d[o]) << 8 | UInt16(d[o + 1]);
            return big ? v : v.byteSwapped
        }
        func f(_ o: Int) -> Float { let v = Float(bitPattern: u32(o)); return v.isFinite ? v : 0 }
        func f64(_ o: Int) -> Float {
            let a = UInt64(u32(o)), b = UInt64(u32(o + 4)); let v = Double(bitPattern: big ? a << 32 | b : b << 32 | a);
            return v.isFinite && abs(v) < 1e12 ? Float(v) : 0
        }
        func v3(_ o: Int) -> V3 { V3(f(o), f(o + 4), f(o + 8)) }
        func vd(_ o: Int) -> V3 { V3(f64(o), f64(o + 8), f64(o + 16)) }
        func tag(_ o: Int) -> String {
            guard o >= 0, o + 4 <= d.count else { return "" }; let b = d[o..<o + 4];
            return String(decoding: big ? Array(b) : b.reversed(), as: UTF8.self)
        }
        func name(_ o: Int, _ n: Int = 32) -> String {
            guard o >= 0, o < d.count else { return "" }; let s = d[o..<min(d.count, o + n)].prefix { $0 != 0 };
            return (String(bytes: s, encoding: .macOSRoman) ?? "").trimmingCharacters(
                in: .whitespacesAndNewlines.union(.controlCharacters))
        }
        /// Basis vectors then origin, as doubles.
        func matrix(_ o: Int) -> float4x4 {
            float4x4(SIMD4(vd(o), 0), SIMD4(vd(o + 24), 0), SIMD4(vd(o + 48), 0), SIMD4(vd(o + 72), 1))
        }
    }
    public enum Failure: LocalizedError {
        case notLegacy, empty;
        public var errorDescription: String? {
            self == .notLegacy
                ? "This is not a Bryce 4 file." : "No objects, terrains or materials were found in this file."
        }
    }

    public init(_ data: Data) throws {
        guard data.starts(with: Data("CCmF".utf8)), data.count > 0x2a0 else { throw Failure.notLegacy }
        var r = Reader(d: [UInt8](data), big: true); var recs: [(Int, Int)] = [], p = 0x290  // container headers are always big-endian
        while p + 16 < r.d.count {
            let a = Int(r.u32(p)), b = Int(r.u32(p + 4));
            if a == b + 12, b > 8, p + a <= r.d.count { recs.append((p, b)); p += a } else { p += 1 }
        }
        var mat: Material?, colors: [V3]?, open: [(id: UUID, at: Int)] = [], stack: [UUID] = [], names: [String] = [],
            failed = 0, approximated = 0, paths = 0
        func setOrder(_ o: Int) -> Bool {
            for b in [true, false] { r.big = b; if r.u32(o + 0x10) == 1 { return true } }; return false
        }
        var top: UUID?  // library entries are named after their contents
        for (o, n) in recs {
            if n == 321 {
                let s = r.name(o + 12, 64); names.append(s); if let t = top, !s.isEmpty { scene[t]?.name = s };
                top = nil; continue
            }
            // child list: 1, 0, count, then (class, kind, address, address)
            r.big = true; var list = false
            for b in [true, false] {
                r.big = b; let k = Int(r.u32(o + 20));
                if r.u32(o + 12) == 1, k > 0, n >= 12 + k * 16, n < 16 + k * 16 + 16,
                    (0..<k).allSatisfy({ ["3dob", "lght", "camr"].contains(r.tag(o + 24 + $0 * 16)) })
                {
                    list = true; break
                }
            }
            if list {
                let k = Int(r.u32(o + 20));
                let kinds = (0..<k).filter { r.tag(o + 24 + $0 * 16) != "camr" }.map { r.tag(o + 28 + $0 * 16) };
                guard kinds.count <= stack.count else { continue }
                let kids = Array(stack.suffix(kinds.count)); stack.removeLast(kinds.count)
                for (id, t) in zip(kids, kinds) { if let i = scene.index(id) { Self.set(&scene.objects[i], t) } }
                let isRoot = (0..<k).contains { r.tag(o + 24 + $0 * 16) == "camr" }
                if !isRoot, let g = stack.last, let i = scene.index(g) {
                    scene.objects[i].kind = .group; for id in kids { scene[id]?.parent = g }
                }
                continue
            }
            guard setOrder(o) else { continue }
            let nm = r.name(o + 0x14)
            if n == 1588 {
                let c = (0..<3).map { k -> V3 in
                    let v = r.u32(o + 0x248 + k * 4);
                    return V3(Float(v >> 16 & 255), Float(v >> 8 & 255), Float(v & 255)) / 255
                }; if colors == nil { colors = c }; continue
            }
            if n == 976 {
                var m = Material(nm.isEmpty ? "Imported" : nm); let v = { (o2: Int) in max(0, min(1, r.f(o + o2))) }
                m.v.diffuseColor = r.v3(o + 0x138); m.v.ambientColor = r.v3(o + 0x170);
                m.v.specularColor = r.v3(o + 0x1a8); m.v.specularHalo = r.v3(o + 0x1e0);
                m.v.transparentColor = r.v3(o + 0x218)
                m.v.diffusion = v(0x250); m.v.ambience = v(0x278); m.v.specularity = v(0x2a0);
                m.v.transparency = v(0x2c8); m.v.reflection = v(0x2f0); m.v.bump = max(-2, min(2, r.f(o + 0x318)));
                m.v.metallicity = v(0x340); let ior = r.f(o + 0x380); m.v.refraction = (1...3).contains(ior) ? ior : 1
                if let c = colors {
                    approximated += 1;
                    m.slots[0] = TexSlot(
                        Texture("Approximation", [TexComponent(Noise(.gradient, 5, octaves: 5), c)]), mapping: 1);
                    if r.u32(o + 0x134) & 7 != 0 {
                        m.sources[Channel.diffuseColor.rawValue] = 1; m.sources[Channel.ambientColor.rawValue] = 1
                    }; m.sources[Channel.bump.rawValue] = m.v.bump != 0 ? 1 : 0
                }
                colors = nil; mat = m; materials.append(m); continue
            }
            if nm == "sunlight" {
                let d = r.vd(o + 0x368);
                if length(d) > 0.5, length(d) < 2 {
                    let s = normalize(d); scene.sky.v.altitude = asin(s.y) / deg;
                    scene.sky.v.azimuth = atan2(s.x, s.z) / deg
                }; continue
            }
            if n == 808 {
                if nm == "perspective" {
                    let f = r.vd(o + 0x1b8), up = r.vd(o + 0x1a0);
                    if length(f) > 0.5 {
                        scene.camera.v.pos = r.vd(o + 0x1d0) * Self.unit; scene.camera.look(at: scene.camera.v.pos + f);
                        let rt = simd_quatf(angle: scene.camera.v.yaw * deg, axis: V3(0, 1, 0)).act(V3(1, 0, 0));
                        scene.camera.v.bank = asin(max(-1, min(1, -dot(up, rt)))) / deg;
                        let fov = r.f64(o + 0x128 + 55 * 8); if fov > 0.02, fov < 3 { scene.camera.v.fov = fov / deg }
                    }
                }; continue
            }
            let form = r.u32(o + 0x114), x = form == 2 ? 648 : 0  // libraries keep 648 more bytes before the shape data
            guard n >= 640 + x, form == 2 || form == 1, r.u32(o + 0x118) & 0x0800_0000 != 0 || form == 1 && !nm.isEmpty
            else { continue }; let n = n - x
            let world = r.matrix(o + 0x188), local = r.matrix(o + 0x128);
            guard length(r.vd(o + 0x188)) > 1e-9 || length(r.vd(o + 0x1a0)) > 1e-9 else { continue }
            var ob = Object(.cube, nm.isEmpty ? "Object" : nm); ob.material = mat ?? Material("Imported"); mat = nil;
            colors = nil
            let low = r.u32(o + 0x11c) & 0xff;
            ob.boolean =
                low & 0x08 != 0 ? .positive : low & 0x10 != 0 ? .negative : low & 0x20 != 0 ? .intersect : .neutral
            var xf = Xform(world), grid = Int(r.u32(o + x + 0x2ec)); let body = o + x + 0x390
            let lname = nm.lowercased(),
                isLight =
                    (820...870).contains(n)
                    && (lname.contains("light") || lname.contains("radial") || lname.contains("parallel"))
            if grid < 16 || grid > 4096 || grid & (grid - 1) != 0 || n <= 900 { grid = 0 }
            let V = Int(r.u32(o + x + 0x290)), N = Int(r.u32(o + x + 0x294)), T = Int(r.u32(o + x + 0x298)),
                U = Int(r.u32(o + x + 0x29c))
            if isLight {
                var l = Light(low & 4 != 0 ? .spot : .radial);
                l.v.color = simd_clamp(r.v3(o + x + 0x290), .zero, V3(repeating: 2));
                l.v.intensity = max(0.1, min(4, r.f64(o + x + 0x29c) / 8)); l.v.range = 6 * Self.unit; ob.kind = .light;
                ob.light = l
            } else if n > 900, V > 2, V < 5_000_000, N >= 0, T > 0, T < 10_000_000, U >= 0, N < 20_000_000,
                U < 20_000_000, n == 860 + 24 * (V + N) + 76 * T + 8 * U
            {
                var m = Mesh(); let b = o + x + 12 + 860, tb = b + 24 * (V + N) + 8 * U;
                m.positions = (0..<V).map { local.point(r.vd(b + $0 * 24)) }
                for t in 0..<T {
                    let q = (0..<3).map { r.u32(tb + t * 76 + $0 * 4) };
                    if q.allSatisfy({ $0 < V }) { m.triangles += [q[0], q[2], q[1]] }
                }
                if m.triangles.isEmpty { failed += 1; continue }; let fit = m.normalizeToUnitBox(), id = UUID();
                scene.meshes[id] = m; ob.kind = .mesh; ob.mesh = id; xf = Xform(world * fit.matrix); xf.scale /= 2  // doubled below with every other shape
            } else if grid > 0 {
                var raw = [UInt16](); raw.reserveCapacity(grid * grid);
                let packed = Int(r.u32(o + x + 0x2f8)), isPacked = r.tag(o + x + 0x2f4) == "rle_", file = r.big;
                r.big = true
                if isPacked {
                    let end = min(o + x + 12 + n, body + packed); var q = body;
                    while q + 4 <= end, raw.count < grid * grid {
                        raw += [UInt16](repeating: r.u16(q + 2), count: min(Int(r.u16(q)), grid * grid - raw.count));
                        q += 4
                    }
                }  // run counts are big-endian in every file
                else if n - 900 >= grid * grid * 2 {
                    raw = (0..<grid * grid).map { r.u16(body + $0 * 2) }
                }
                r.big = file
                // Windows files mix both byte orders for heights: the right one gives the smoother land.
                let swapped = raw.map(\.byteSwapped);
                func rough(_ v: [UInt16]) -> Int { zip(v, v.dropFirst()).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } }
                let h = (rough(swapped) < rough(raw) ? swapped : raw).map { Float($0) / 65535 }
                guard h.count == grid * grid else { failed += 1; continue }; ob.kind = .terrain;
                ob.terrain = Terrain(n: grid, h: h); xf.scale /= 2
            } else if n > 2000, !lname.hasPrefix("path") {
                failed += 1; continue
            } else if lname.hasPrefix("path") {
                ob.kind = .path; let k = Int(r.u32(o + x + 0x294));
                if k > 1, n == 704 + 100 * k {
                    ob.points = (0..<k).map { r.vd(o + x + 0x2cc + $0 * 100) }
                } else {
                    paths += 1; ob.points = [V3(0, 0, 0), V3(0, 0, 1)]
                }
            } else {
                Self.set(&ob, Self.guess(lname))
            }
            if lname.hasPrefix("group") { ob.kind = .group }
            ob.xf = xf; if stack.isEmpty { top = ob.id }; scene.objects.append(ob); stack.append(ob.id);
            open.append((ob.id, o))
        }
        for i in scene.objects.indices {
            var o = scene.objects[i]; o.xf.pos *= o.parent == nil ? Self.unit : 1;
            if o.kind == .group {
                o.xf.scale *= o.parent == nil ? Self.unit : 1
            } else if o.kind != .path {
                o.xf.scale *= o.parent == nil ? Self.unit * 2 : 2
            } else if o.parent == nil {
                o.xf.scale *= Self.unit
            }
            if o.kind == .plane { o.xf.scale = V3(1, 1, 1) };
            o.xf.scale = o.xf.scale.replacing(with: 1e-3, where: abs(o.xf.scale) .< 1e-6); scene.objects[i] = o
        }
        for i in scene.objects.indices where scene.objects[i].name == "Object" {
            scene.objects[i].name = scene.objects[i].kind.rawValue.capitalized
        }
        if names.count == materials.count {
            for i in materials.indices where !names[i].isEmpty { materials[i].name = names[i] }
        }
        guard !scene.objects.isEmpty || !materials.isEmpty else { throw Failure.empty }
        if approximated > 0 {
            notes.append(
                "\(approximated) materials use layered textures. Their colours and channel values were read; the pattern itself is approximated."
            )
        }
        if failed > 0 { notes.append("\(failed) objects could not be read and were skipped.") }
        if paths > 0 { notes.append("\(paths) motion paths were placed without their curve.") }
        notes.append(
            "Sun direction, camera, objects, groups, booleans, meshes and terrains were read. Other sky settings and animation were not."
        )
    }
    static func guess(_ n: String) -> String {
        for (k, v) in [
            ("sph", "sphr"), ("ellip", "sphr"), ("cub", "cube"), ("brick", "cube"), ("cyl", "cylr"), ("con", "cone"),
            ("pyr", "pyra"), ("tor", "toru"), ("plane", "plne"), ("water", "plne"), ("ground", "plne"),
            ("cloud", "plne"), ("slab", "slab"), ("dis", "disc"), ("squ", "sqre"), ("pic", "sqre"),
        ] where n.hasPrefix(k) || (v == "plne" && n.contains("plane")) { return v }; return "cube"
    }
    static func set(_ o: inout Object, _ t: String) {
        if o.kind == .light {
            let k: [String: LightKind] = [
                "sphr": .radial, "cone": .spot, "pyra": .squareSpot, "cube": .squareParallel, "cylr": .roundParallel,
            ]
                ;
            if let k = k[t] { o.light?.kind = k }; return
        }; if t == "symh" { o.terrain?.lattice = true };
        if o.kind == .mesh || o.kind == .terrain || o.kind == .path { return };
        let m: [String: Kind] = [
            "sphr": .sphere, "cube": .cube, "cylr": .cylinder, "cone": .cone, "pyra": .pyramid, "toru": .torus,
            "plne": .plane, "slab": .slab, "sqre": .square, "grou": .group,
        ]
            ;
        if let k = m[t] { o.kind = k } else if t.hasPrefix("dis") || t == "circ" { o.kind = .disc }
    }
}
