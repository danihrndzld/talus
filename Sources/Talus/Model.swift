import SwiftUI
import UniformTypeIdentifiers
import TalusCore
import simd

extension UTType { static let talus = UTType(exportedAs: "app.talus.scene") }
enum Room: String, CaseIterable, Identifiable {
    case create = "Create", edit = "Edit", sky = "Sky"; var id: String { rawValue }
}
enum Tool: String, CaseIterable, Identifiable {
    case move = "Move", rotate = "Rotate", scale = "Scale"; var id: String { rawValue };
    var symbol: String {
        switch self {
        case .move: "move.3d";
        case .rotate: "rotate.3d";
        case .scale: "scale.3d"
        }
    }
}
enum ViewKind: String, CaseIterable, Identifiable {
    case camera = "Camera", director = "Director", top = "Top", bottom = "Bottom", front = "Front", back = "Back",
        left = "Left", right = "Right";
    var id: String { rawValue }; var isOrtho: Bool { self != .camera && self != .director }
    var symbol: String { self == .camera ? "video" : self == .director ? "cube.transparent" : "square.dashed" }
}
enum Display: String, CaseIterable, Identifiable {
    case render = "Rendered", both = "Rendered + Wireframe", wire = "Wireframe"; var id: String { rawValue }
    var short: String { self == .both ? "Both" : rawValue }
}
enum Lab: String, Identifiable {
    case terrain, material, sky, mesh, motion, pictures, options, movie, replicate, randomize, summary;
    var id: String { rawValue }
}

/// The open document: the scene plus everything the window shows about it.
final class Model: ReferenceFileDocument {
    static let readableContentTypes = [UTType.talus]
    @Published private(set) var scene: Scene { didSet { shown = scene.at(time); touched() } }
    @Published var time = 0.0 { didSet { if time != oldValue { shown = scene.at(time); touched() } } }
    /// The scene at the current time, which is what every view draws and edits.
    @Published private(set) var shown: Scene
    @Published var selection = Set<UUID>() { didSet { if selection != oldValue { touched() } } }
    @Published var room = Room.create; @Published var tool = Tool.move; @Published var lab: Lab?;
    @Published var viewKind = ViewKind.camera { didSet { touched() } };
    @Published var display = Display(rawValue: Prefs.kept("display", "")) ?? .both {
        didSet { Prefs.d.set(display.rawValue, forKey: "display"); touched() }
    }; @Published var mode = RenderMode.beauty { didSet { touched() } }
    @Published var director = CameraValues() { didSet { touched() } }; @Published var orthoCentre = V3(0, 10, 0);
    @Published var orthoScale: Float = 90
    @Published var autoKey = false; @Published var playing = false;
    @Published var showTimeline = Prefs.kept("timeline", true) {
        didSet { Prefs.d.set(showTimeline, forKey: "timeline") }
    }; @Published var snapToGrid = Prefs.kept("snap", false) { didSet { Prefs.d.set(snapToGrid, forKey: "snap") } };
    @Published var grid = Float(max(0.01, Prefs.kept("grid", 5.0))) {
        didSet { Prefs.d.set(Double(grid), forKey: "grid") }
    }
    @Published var note: Note?;
    @Published var livePreview = Prefs.kept("livePreview", true) {
        didSet { Prefs.d.set(livePreview, forKey: "livePreview") }
    }; @Published var solo = false { didSet { touched() } }
    @Published var guides = Prefs.kept("guides", false) { didSet { Prefs.d.set(guides, forKey: "guides") } };
    @Published var showKeys = false; @Published var showHistory = false; @Published var historyChanged = 0
    /// The part of the picture to render, in 0...1 of its width and height, and whether the user is drawing it now.
    @Published var region: CGRect?; @Published var drawingRegion = false
    let run = RenderRun()
    weak var undo: UndoManager?
    private var lastEdit = ("", Date.distantPast), player: Timer?
    static let step = 1.0 / 30

    init(_ s: Scene = .starter()) { scene = s; shown = s.at(0); run.model = self; resetDirector() }
    init(configuration c: ReadConfiguration) throws {
        guard let d = c.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) };
        let s = try Scene.load(d); scene = s; shown = s.at(0); run.model = self; resetDirector()
    }
    /// Forgets the last edit, because a later edit must mark the document changed again.
    func snapshot(contentType: UTType) throws -> Scene {
        lastEdit = ("", .distantPast)
        return scene
    }
    func fileWrapper(snapshot: Scene, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try snapshot.data())
    }
    private func resetDirector() {
        director.pos = V3(120, 110, -160); var c = Camera(); c.v = director; c.look(at: V3(0, 5, 0)); director = c.v
    }

    // MARK: final picture
    /// Any change to what the view shows brings back the live picture; the final one keeps rendering.
    private func touched() { if run.showing { run.showing = false } }
    func pictureSize(_ k: Double, _ panorama: Bool) -> (Int, Int) {
        let w = max(1, Int(Double(scene.render.width) * k));
        return (w, panorama ? max(1, w / 2) : max(1, Int(Double(scene.render.height) * k)))
    }
    var title: String {
        (NSDocumentController.shared.currentDocument ?? NSDocumentController.shared.documents.first)?.displayName.map {
            ($0 as NSString).deletingPathExtension
        } ?? "Scene"
    }
    func render() {
        let p = Prefs.d.bool(forKey: "panorama"), z = pictureSize(Prefs.d.double(forKey: "renderScale"), p);
        drawingRegion = false; note = nil; if playing { play() };
        run.start(
            shown, original: scene, name: title, width: z.0, height: z.1, panorama: p, mode: Prefs.mode, time: time,
            area: region)
    }
    func stopWork() { if run.running { run.stop() } else { Jobs.shared.list.last?.stop() } }
    func drawRegion() {
        if viewKind != .camera { viewKind = .camera }; run.showing = false; region = nil; drawingRegion = true;
        note = Note("Drag over the part you want to render. Esc cancels.", .notice)
    }
    /// Swaps the whole scene as one undo step.
    func replace(_ s: Scene, _ name: String) {
        register(scene, selection, name); lastEdit = ("", .distantPast); selection = []; scene = s
    }
    func recall(_ i: Int) {
        if let v = scene.savedCameras[i] {
            if viewKind != .camera { viewKind = .camera }; edit("Recall View") { $0.camera.v = v }
        } else {
            note = Note("View \(i + 1) is empty. Press ⌥⇧\(i + 1) to save one.")
        }
    }
    func store(_ i: Int) {
        edit("Save View") { $0.savedCameras[i] = $0.camera.v }; note = Note("Saved as view \(i + 1)")
    }

    // MARK: editing
    /// Changes the scene at the current time. Repeated edits with the same name and `live` become one undo step.
    func edit(_ name: String, live: Bool = false, _ body: (inout Scene) -> Void) {
        let old = scene, before = shown; var s = before; body(&s); guard s != before else { return }
        if s.camera.v == before.camera.v && s.camera.parent == before.camera.parent {
            s.camera.v = old.camera.v
        } else if let p = s.camera.parent, let m = s.worlds()[p] {
            s.camera.v.pos -= m.point(.zero)
        }
        if autoKey || !s.timeline.tracks.isEmpty { keyChanges(&s, before) }
        let same = live && lastEdit.0 == name && Date().timeIntervalSince(lastEdit.1) < 0.8;
        lastEdit = (live ? name : "", Date())
        if !same { register(old, selection, name) }; scene = s; selection = selection.filter { s.index($0) != nil }
    }
    private func register(_ old: Scene, _ sel: Set<UUID>, _ name: String) {
        undo?.registerUndo(withTarget: self) { m in
            m.register(m.scene, m.selection, name); m.lastEdit = ("", .distantPast); m.scene = old; m.selection = sel
        }; undo?.setActionName(name)
    }
    private func keyChanges(_ s: inout Scene, _ before: Scene) {
        let was = Dictionary(before.objects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
            tracked = Set(s.timeline.tracks.map { "\($0.object?.uuidString ?? "")\($0.keys.kind)" }), auto = autoKey,
            t = time
        func put(_ kind: TrackKind, _ id: UUID?) {
            let has = tracked.contains("\(id?.uuidString ?? "")\(kind)"); guard has || auto else { return }
            if !has && t > 0 {
                var q = before; q.timeline = s.timeline; q.key(kind, id, at: 0); s.timeline = q.timeline
            }; s.key(kind, id, at: t)
        }
        for o in s.objects {
            guard let b = was[o.id], b != o else { continue }
            if b.xf != o.xf || b.pathPosition != o.pathPosition || b.torusRadius != o.torusRadius
                || b.terrain?.clipLow != o.terrain?.clipLow || b.terrain?.clipHigh != o.terrain?.clipHigh
            {
                put(.transform, o.id)
            }
            if b.material.v != o.material.v { put(.material, o.id) };
            if b.light?.v != o.light?.v { put(.light, o.id) }; if b.terrain?.h != o.terrain?.h { put(.terrain, o.id) }
        }
        if s.camera.v != before.camera.v && viewKind != .director && s.camera.v != scene.camera.v { put(.camera, nil) };
        if s.sky.v != before.sky.v { put(.sky, nil) }
    }
    func bind<T>(_ k: WritableKeyPath<Scene, T>, _ name: String) -> Binding<T> {
        Binding {
            self.shown[keyPath: k]
        } set: { v in
            self.edit(name, live: true) { $0[keyPath: k] = v }
        }
    }
    /// Binding to one property of an object; `all` applies the change to the whole selection.
    func bind<T>(_ id: UUID, _ k: WritableKeyPath<Object, T>, _ name: String, or d: T, all: Bool = true) -> Binding<T> {
        Binding {
            self.shown[id]?[keyPath: k] ?? d
        } set: { v in
            self.edit(name, live: true) { s in
                for i in s.objects.indices
                where s.objects[i].id == id || all && self.selection.contains(s.objects[i].id) {
                    s.objects[i][keyPath: k] = v
                }
            }
        }
    }
    var primary: Object? {
        selection.count == 1 ? shown[selection.first!] : shown.objects.last { selection.contains($0.id) }
    }
    var picked: [Object] { shown.objects.filter { selection.contains($0.id) } }
    /// Selected objects whose parents are not selected too.
    func tops(_ s: Scene) -> [Int] {
        s.objects.indices.filter { i in
            let o = s.objects[i];
            return selection.contains(o.id) && !o.locked
                && !(o.parent.map { p in selection.contains(p) || !selection.isDisjoint(with: ancestors(p, s)) }
                    ?? false)
        }
    }
    func ancestors(_ id: UUID, _ s: Scene) -> Set<UUID> {
        var out = Set<UUID>(), p = s[id]?.parent; while let q = p, !out.contains(q) { out.insert(q); p = s[q]?.parent };
        return out
    }
    func box(_ s: Scene, _ ids: Set<UUID>? = nil) -> (V3, V3)? {
        let w = s.worlds(),
            b = s.objects.filter { (ids ?? selection).contains($0.id) }.map { s.bounds($0, w) }.filter {
                $0.0.x.isFinite
            }
        ; return b.isEmpty ? nil : (b.map(\.0).reduce(b[0].0, simd_min), b.map(\.1).reduce(b[0].1, simd_max))
    }
    /// Applies a world-space change to each selected object, whatever its parent.
    func transform(_ name: String, live: Bool = false, _ f: (Int, float4x4) -> float4x4) {
        edit(name, live: live) { s in
            let w = s.worlds();
            for (n, i) in tops(s).enumerated() {
                let o = s.objects[i], pm = o.parent.flatMap { w[$0] } ?? matrix_identity_float4x4;
                s.objects[i].xf = Xform(pm.inverse * f(n, w[o.id]!))
            }
        }
    }
    func move(_ d: V3, _ name: String = "Move", live: Bool = false) {
        transform(name, live: live) { _, m in
            var m = m; m[3] += SIMD4(d, 0); return m
        }
    }
    func snapped(_ p: V3) -> V3 {
        snapToGrid ? (p / max(0.01, grid)).rounded(.toNearestOrAwayFromZero) * max(0.01, grid) : p
    }

    // MARK: creating
    var focus: V3 {
        switch viewKind {
        case .camera, .director:
            let v = view(1), f = v.forward; let d: Float = f.y < -0.02 ? min(160, max(40, -v.pos.y / f.y)) : 90;
            var p = v.pos + f * d; p.y = 0; return p;
        default: return orthoCentre * V3(1, 0, 1)
        }
    }
    func add(_ o: Object, rest: Bool = true) {
        var o = o;
        if o.kind == .plane || o.kind == .slab {
            o.xf.pos = V3(0, o.xf.pos.y, 0)
        } else {
            o.xf.pos = snapped(focus); if rest { o.xf.pos.y += abs(o.xf.scale.y) / 2 }
        }
        edit("Create \(o.name)") { $0.objects.append(o) }; selection = [o.id]
    }
    func create(_ k: Kind) {
        var o = Object(k, "\(k.rawValue.capitalized) \(scene.objects.filter { $0.kind == k }.count + 1)")
        if k == .plane { o.material = Presets.materials[0].items[0] }
        switch k {
        case .path: o.xf.scale = V3(1, 1, 1); o.points = (0..<5).map { V3(Float($0 - 2) * 20, 10, Float($0 % 2) * 16) }
        case .plane: o.xf.scale = V3(1, 1, 1)
        case .slab: o.xf.scale = V3(1, 20, 1); o.xf.pos.y = 60
        case .light: o.light = Light(); o.xf.scale = V3(6, 6, 6)
        case .terrain: createTerrain(.mountains); return
        case .mesh: createStone(); return
        default: break
        }
        add(o)
    }
    func createTerrain(_ f: LandForm, lattice: Bool = false) {
        var o = Object(
            .terrain, lattice ? "Lattice" : f.rawValue, Xform(scale: lattice ? V3(40, 40, 40) : V3(120, 36, 120)));
        var t = Terrain.make(f, n: 256, seed: .random(in: 1...99999)); t.lattice = lattice;
        if lattice { t.clipLow = 0.06 }; o.terrain = t;
        o.material =
            Presets.materials.flatMap(\.items).first { $0.name.localizedCaseInsensitiveContains("granite") }
            ?? Material();
        add(o)
    }
    func createStone() {
        let id = UUID(); var o = Object(.mesh, "Stone", Xform(scale: V3(18, 13, 18))); o.mesh = id;
        o.material =
            Presets.materials.flatMap(\.items).first { $0.name.localizedCaseInsensitiveContains("granite") }
            ?? Material();
        let m = Mesh.stone(seed: .random(in: 1...99999)); o.xf.pos = focus + V3(0, 6, 0);
        edit("Create Stone") {
            $0.meshes[id] = m; $0.objects.append(o)
        }; selection = [o.id]
    }
    func createLight(_ k: LightKind) {
        var o = Object(.light, k.label, Xform(scale: k == .radial ? V3(6, 6, 6) : V3(20, 30, 20))); o.light = Light(k);
        o.xf.pos = focus + V3(0, 45, 0); edit("Create Light") { $0.objects.append(o) }; selection = [o.id]
    }
    func createPicture(_ p: Picture) {
        var o = Object(.square, p.name);
        let i = decodeImage(p.png), a = i.map { Float($0.width) / Float(max(1, $0.height)) } ?? 1;
        o.xf.scale = V3(30 * a, 1, 30); o.xf.rot = V3(-90, 0, 0); o.xf.pos = focus + V3(0, 15, 0);
        o.material = Material(p.name) { m in
            var t = Texture(p.name); t.picture = p.id; m.use(0, t, mapping: 2, [.diffuseColor, .ambientColor]);
            m.sources[Channel.transparency.rawValue] = 0
        };
        edit("Create Picture Object") {
            if !$0.pictures.contains(where: { $0.id == p.id }) { $0.pictures.append(p) }; $0.objects.append(o)
        }; selection = [o.id]
    }
    func insert(_ s: Scene, _ name: String) {
        var s = s; let ids = Set(s.objects.map(\.id));
        let c = box(s, ids).map { ($0.0 + $0.1) / 2 * V3(1, 0, 1) } ?? .zero, d = focus - c;
        for i in s.objects.indices where s.objects[i].parent == nil {
            if s.objects[i].kind != .plane { s.objects[i].xf.pos += d }
        }
        var made = Set<UUID>();
        edit("Insert \(name)") { t in
            var m = s; let src = m.objects; m.objects = []; let new = m.copy(src); t.merge(m); made = new
        }; selection = made
    }

    // MARK: arranging
    enum Edge: String, CaseIterable { case low = "Minimum", mid = "Centre", high = "Maximum" }
    func align(_ axis: Int, _ e: Edge) {
        let s = shown, w = s.worlds(); guard let all = box(s) else { return };
        func at(_ b: (V3, V3)) -> Float { e == .low ? b.0[axis] : e == .high ? b.1[axis] : (b.0[axis] + b.1[axis]) / 2 }
        let ids = tops(s).map { s.objects[$0] };
        transform("Align") { n, m in
            var m = m; m[3][axis] += at(all) - at(s.bounds(ids[n], w)); return m
        }
    }
    func distribute(_ axis: Int) {
        let s = shown, ids = tops(s).map { s.objects[$0].id }, w = s.worlds(); guard ids.count > 2 else { return };
        let p = ids.map { w[$0]![3][axis] }, order = p.indices.sorted { p[$0] < p[$1] }, lo = p.min()!, hi = p.max()!;
        var rank = [Int](repeating: 0, count: p.count); for (r, i) in order.enumerated() { rank[i] = r }
        transform("Distribute") { n, m in
            var m = m; m[3][axis] = lo + (hi - lo) * Float(rank[n]) / Float(ids.count - 1); return m
        }
    }
    func snapGrid() {
        transform("Snap to Grid") { _, m in
            var m = m;
            let p =
                (V3(m[3].x, m[3].y, m[3].z) / max(0.01, self.grid)).rounded(.toNearestOrAwayFromZero)
                * max(0.01, self.grid);
            m[3] = SIMD4(p, 1); return m
        }
    }
    func toGround() {
        let s = shown, w = s.worlds(), ids = tops(s).map { s.objects[$0] };
        transform("Drop to Ground") { n, m in
            var m = m; m[3].y -= s.bounds(ids[n], w).0.y; return m
        }
    }
    /// Lowers or raises each object until its base meets whatever lies under its centre.
    func toLand() {
        let s = shown, w = s.worlds(), ids = tops(s).map { s.objects[$0] }; var under = s;
        let gone = selection.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) };
        for i in under.objects.indices where gone.contains(under.objects[i].id) { under.objects[i].hidden = true }
        let r = try? Renderer.shared.get();
        transform("Drop to Land") { n, m in
            var m = m; let b = s.bounds(ids[n], w), top = V3(m[3].x, 5000, m[3].z);
            let v = Viewpoint(
                pos: top, right: V3(1, 0, 0), up: V3(0, 0, 1), forward: V3(0, -1, 0), scale: 0.01,
                projection: .orthographic)
            guard let j = try? r?.job(under, view: v, width: 1, height: 1, mode: .objectID), (try? j.step()) != nil,
                j.pixel(0, 0).x > 0
            else { m[3].y -= b.0.y; return m }; m[3].y += 5000 - j.pixel(0, 0).y - b.0.y; return m
        }
    }
    func toCentre() {
        transform("Move to World Centre") { _, m in
            var m = m; m[3] = SIMD4(0, 0, 0, 1); return m
        }
    }
    func together() {
        let s = shown, w = s.worlds(), ids = tops(s).map { s.objects[$0] }; guard let f = ids.first else { return };
        let b = s.bounds(f, w), c = (b.0 + b.1) / 2;
        transform("Snap Together") { n, m in
            let q = s.bounds(ids[n], w); var m = m; m[3] += SIMD4(c - (q.0 + q.1) / 2, 0); return m
        }
    }
    func duplicate(_ step: Xform, times: Int) {
        var new = Set<UUID>();
        edit(times > 1 ? "Replicate" : "Duplicate") { s in
            let ids = selection.reduce(into: Set<UUID>()) {
                $0.formUnion(s[$1]?.kind == .group ? s.descendants($1) : [$1])
            }; new = s.copy(s.objects.filter { ids.contains($0.id) }, step: step, times: times)
        }; if !new.isEmpty { selection = new }
    }
    func randomize(pos: V3, rot: V3, size: Float) {
        func r(_ x: Float) -> Float { x > 0 ? .random(in: -x...x) : 0 };
        edit("Randomize") { s in
            for i in tops(s) {
                s.objects[i].xf.pos += V3(r(pos.x), r(pos.y), r(pos.z));
                s.objects[i].xf.rot += V3(r(rot.x), r(rot.y), r(rot.z)); s.objects[i].xf.scale *= 1 + r(min(size, 0.95))
            }
        }
    }
    func group() { var id: UUID?; edit("Group") { id = $0.group(selection) }; if let id { selection = [id] } }
    func ungroup() {
        let gs = selection; var kids = Set<UUID>();
        edit("Ungroup") { s in
            for g in gs where s[g]?.kind == .group { kids.formUnion(s.children(g).map(\.id)); s.ungroup(g) }
        }; if !kids.isEmpty { selection = kids }
    }
    func delete() {
        let d = selection.filter { !(scene[$0]?.locked ?? false) }; edit("Delete") { $0.delete(d) };
        selection.subtract(d)
    }
    func lock() {
        edit("Lock") { s in
            for i in s.objects.indices where selection.contains(s.objects[i].id) { s.objects[i].locked.toggle() }
        }
    }
    func hide() {
        edit("Hide") { s in
            for i in s.objects.indices where selection.contains(s.objects[i].id) { s.objects[i].hidden = true }
        }
    }
    func showAll() { edit("Show All") { s in for i in s.objects.indices { s.objects[i].hidden = false } } }
    func convert(_ k: Kind) {
        edit("Convert") { s in
            for i in s.objects.indices where selection.contains(s.objects[i].id) {
                let o = s.objects[i]; guard o.kind != .group, o.kind != k else { continue }
                if k == .mesh {
                    guard var m = o.kind == .terrain ? o.terrain?.mesh(grid: 257) : Mesh.primitive(o, detail: 48) else {
                        continue
                    }; m.computeNormals(); let id = UUID(); s.meshes[id] = m; s.objects[i].mesh = id
                } else if k == .terrain, o.terrain == nil {
                    s.objects[i].terrain = .make(.hills, n: 256, seed: 1)
                } else if k == .light, o.light == nil {
                    s.objects[i].light = Light()
                }
                s.objects[i].kind = k
            }
        }
    }
    func resetTransform(_ part: String) {
        edit("Reset \(part)") { s in
            for i in tops(s) {
                switch part {
                case "Position": s.objects[i].xf.pos = .zero;
                case "Rotation": s.objects[i].xf.rot = .zero;
                default: s.objects[i].xf.scale = V3(20, 20, 20)
                }
            }
        }
    }
    func flip(_ a: Int) { edit("Flip") { s in for i in tops(s) { s.objects[i].xf.scale[a] *= -1 } } }
    func select(_ f: (Object) -> Bool) { selection = Set(shown.objects.filter { f($0) && !$0.hidden }.map(\.id)) }

    // MARK: clipboard
    static let clip = NSPasteboard.PasteboardType("app.talus.objects")
    static var material: Material?, xform: Xform?
    func copy() {
        let ids = selection.reduce(into: Set<UUID>()) {
            $0.formUnion(scene[$1]?.kind == .group ? scene.descendants($1) : [$1])
        }; var s = Scene(); s.objects = shown.objects.filter { ids.contains($0.id) };
        guard !s.objects.isEmpty else { return }; let m = Set(s.objects.compactMap(\.mesh));
        s.meshes = scene.meshes.filter { m.contains($0.key) }; s.pictures = scene.pictures;
        if let d = try? s.data() {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setData(d, forType: Self.clip)
        }; Self.material = primary?.material; Self.xform = primary?.xf
    }
    func paste() {
        guard let d = NSPasteboard.general.data(forType: Self.clip), var s = try? Scene.load(d) else { return };
        let src = s.objects; s.objects = []; let new = s.copy(src); edit("Paste") { $0.merge(s) }; selection = new
    }
    func setMaterial(_ m: Material) {
        edit("Apply Material") { s in
            let ids = selection.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) };
            for i in s.objects.indices where ids.contains(s.objects[i].id) && s.objects[i].kind != .light {
                s.objects[i].material = m
            }
        }
    }

    // MARK: camera
    func view(_ aspect: Float) -> Viewpoint {
        switch viewKind {
        case .camera: return Viewpoint(shown.camera)
        case .director: var c = Camera(); c.v = director; return Viewpoint(c)
        default:
            let (f, u): (V3, V3) =
                switch viewKind {
                case .top: (V3(0, -1, 0), V3(0, 0, 1));
                case .bottom: (V3(0, 1, 0), V3(0, 0, 1));
                case .front: (V3(0, 0, 1), V3(0, 1, 0));
                case .back: (V3(0, 0, -1), V3(0, 1, 0));
                case .left: (V3(1, 0, 0), V3(0, 1, 0));
                default: (V3(-1, 0, 0), V3(0, 1, 0))
                }
            return Viewpoint(
                pos: orthoCentre - f * 3000, right: cross(u, f), up: u, forward: f, scale: orthoScale,
                projection: .orthographic)
        }
    }
    func camera(_ name: String = "Move Camera", _ f: (inout Camera) -> Void) {
        if viewKind == .director {
            var c = Camera(); c.v = director; f(&c); director = c.v
        } else {
            edit(name, live: true) { f(&$0.camera) }
        }
    }
    func orbit(_ dx: Float, _ dy: Float) {
        guard !viewKind.isOrtho else { return }; let c = box(shown).map { ($0.0 + $0.1) / 2 } ?? focus + V3(0, 8, 0)
        camera("Orbit Camera") { k in
            let d = k.v.pos - c, r = max(1, length(d));
            var a = atan2(d.x, d.z) + dx * 0.008, e = asin(max(-1, min(1, d.y / r))) + dy * 0.008;
            e = max(-1.5, min(1.5, e)); if a > .pi { a -= 2 * .pi };
            k.v.pos = c + V3(sin(a) * cos(e), sin(e), cos(a) * cos(e)) * r; k.look(at: c)
        }
    }
    func turn(_ dx: Float, _ dy: Float) {
        camera("Turn Camera") {
            $0.v.yaw += dx * 0.15; $0.v.pitch = max(-89, min(89, $0.v.pitch - dy * 0.15))
        }
    }
    func pan(_ dx: Float, _ dy: Float, height: Float) {
        let v = view(1);
        if viewKind.isOrtho {
            orthoCentre -= (v.right * dx - v.up * dy) * (2 * orthoScale / height)
        } else {
            let k = 2 * v.scale * max(30, length(focus - v.pos)) / height;
            camera { $0.v.pos -= (v.right * dx - v.up * dy) * k }
        }
    }
    func dolly(_ d: Float) {
        if viewKind.isOrtho {
            orthoScale = max(1, min(5000, orthoScale * exp(-d * 0.01)))
        } else {
            let f = view(1).forward; camera { $0.v.pos += f * d * 0.6 }
        }
    }
    func frame() {
        let s = shown;
        guard
            let b = box(
                s,
                selection.isEmpty
                    ? Set(
                        s.objects.filter {
                            $0.kind != .plane && $0.kind != .slab && $0.kind != .light && $0.kind != .path
                        }.map(\.id)) : selection)
        else { return }; let c = (b.0 + b.1) / 2, r = max(2, length(b.1 - b.0) / 2)
        if viewKind.isOrtho {
            orthoCentre = c; orthoScale = r * 1.3
        } else {
            let v = view(1); var f = v.forward; f.y = min(f.y, -0.15); f = normalize(f);
            camera("Frame") {
                $0.v.pos = c - f * r / sin(atan(v.scale)) * 1.15; $0.look(at: c)
            }
        }
    }

    // MARK: playing
    func play() {
        playing.toggle(); player?.invalidate(); guard playing else { return };
        if time >= scene.timeline.duration { time = 0 }; var last = Date()
        player = Timer.scheduledTimer(withTimeInterval: Self.step, repeats: true) { [weak self] t in
            guard let m = self, m.playing else { t.invalidate(); return }; let n = Date();
            m.time += n.timeIntervalSince(last); last = n; if m.time >= m.scene.timeline.duration { m.time = 0 }
        }
    }
    func setTime(_ t: Double) {
        let f = Double(scene.timeline.fps); time = max(0, min(scene.timeline.duration, (t * f).rounded() / f))
    }
    /// Adds a key for the selection, or for the camera and sky when nothing is selected.
    func addKey(_ kinds: [TrackKind]? = nil) {
        let t = time;
        edit("Add Key") { s in
            if selection.isEmpty {
                for k in kinds ?? [.camera, .sky] { s.key(k, nil, at: t) }
            } else {
                for id in selection { for k in kinds ?? [.transform, .material] { s.key(k, id, at: t) } }
            }
        }
    }
}

/// Runs the renderer on its own queue and always shows the newest request.
final class LiveRenderer {
    private let q: DispatchQueue, lock = NSLock(); private var gen = 0
    init(_ name: String, _ qos: DispatchQoS = .userInitiated) {
        q = DispatchQueue(label: "app.talus." + name, qos: qos)
    }
    private func bump() -> Int { lock.lock(); defer { lock.unlock() }; gen += 1; return gen }
    private func current(_ g: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return gen == g }
    func stop() { _ = bump() }
    func start(
        _ s: Scene, view: Viewpoint, width: Int, height: Int, mode: RenderMode = .beauty, time: Double = 0,
        selection: Set<UUID> = [], samples: Int, _ show: @escaping (Result<CGImage, Error>, Int) -> Void
    ) {
        let g = bump();
        q.async { [self] in
            guard current(g) else { return }
            do {
                let j = try Renderer.shared.get().job(
                    s, view: view, width: width, height: height, mode: mode, time: time, selection: selection,
                    progressive: true);
                var first = true
                // the first pass always finishes, so a long drag keeps showing new pictures
                while j.sample < samples, first || current(g) {
                    try j.step(cancelled: { !first && !self.current(g) });
                    if first || current(g), let i = j.image {
                        let n = j.sample; DispatchQueue.main.async { show(.success(i), n) }
                    }; first = false
                }
            } catch { DispatchQueue.main.async { show(.failure(error), 0) } }
        }
    }
}
