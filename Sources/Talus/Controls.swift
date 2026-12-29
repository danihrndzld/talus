import SwiftUI
import UniformTypeIdentifiers
import TalusCore
import simd

extension V3 { var color: Color { Color(.sRGB, red: Double(x), green: Double(y), blue: Double(z)) } }
struct Num: View {
    let label: String; @Binding var v: Float; var range: ClosedRange<Float>? = 0...1; var digits = 2
    init(_ l: String, _ v: Binding<Float>, _ r: ClosedRange<Float>? = 0...1, digits: Int = 2) {
        label = l; _v = v; range = r; self.digits = digits
    }
    var body: some View {
        Row(label) {
            HStack(spacing: Space.s) {
                if let r = range { slider(r).labelsHidden().accessibilityLabel(label) }
                TextField(label, value: $v, format: .number.precision(.fractionLength(0...digits))).labelsHidden()
                    .multilineTextAlignment(.trailing).textFieldStyle(.roundedBorder).monospacedDigit()
                    .frame(width: Size.number).accessibilityLabel(label)
            }
        }
    }
    /// A range with both signs fills from zero.
    @ViewBuilder private func slider(_ r: ClosedRange<Float>) -> some View {
        let b = Binding {
            max(r.lowerBound, min(r.upperBound, v))
        } set: {
            v = $0
        }
        if #available(macOS 26, *), r.lowerBound < 0, r.upperBound > 0 {
            Slider(value: b, in: r, neutralValue: 0) { Text(label) }
        } else {
            Slider(value: b, in: r) { Text(label) }
        }
    }
}
/// A whole number that goes up and down in steps.
struct Count: View {
    let label: String; @Binding var v: Int; let range: ClosedRange<Int>, step: Int
    init(_ l: String, _ v: Binding<Int>, _ r: ClosedRange<Int>, step: Int = 1) {
        label = l; _v = v; range = r; self.step = step
    }
    var body: some View {
        let low = Double(range.lowerBound), high = Double(range.upperBound)
        Stepper(
            label,
            value: Binding {
                Double(v)
            } set: {
                v = Int(max(low, min(high, $0.rounded())))
            }, in: low...high, step: Double(step), format: .number)
    }
}
struct Vec: View {
    let label: String; @Binding var v: V3
    init(_ l: String, _ v: Binding<V3>) { label = l; _v = v }
    private static let axes = ["X", "Y", "Z"]
    var body: some View {
        // three numbers need the room more than their name
        Row(label, least: Size.shortLabel) {
            HStack(spacing: Space.xs) {
                ForEach(0..<3, id: \.self) { i in
                    Scrub(
                        label: Self.axes[i],
                        v: Binding {
                            v[i]
                        } set: {
                            v[i] = $0
                        })
                    TextField(
                        Self.axes[i],
                        value: Binding {
                            abs(v[i]) < 0.005 ? 0 : v[i]
                        } set: {
                            v[i] = $0
                        },
                        format: .number.precision(.fractionLength(0...(abs(v[i]) < 10 ? 2 : abs(v[i]) < 100 ? 1 : 0)))
                    ).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        // the same width whatever the number, so the columns of all rows line up
                        .frame(minWidth: Space.xl, idealWidth: Size.axis, maxWidth: Size.axis)
                        .help("\(v[i])").accessibilityLabel("\(label) \(Self.axes[i])")
                }
            }
        }
    }
}
struct Tint: View {
    let label: String; @Binding var v: V3
    init(_ l: String, _ v: Binding<V3>) { label = l; _v = v }
    var body: some View {
        Row(label) {
            ColorPicker(
                label,
                selection: Binding {
                    v.color
                } set: { c in
                    let n = NSColor(c).usingColorSpace(.sRGB) ?? .white;
                    v = V3(Float(n.redComponent), Float(n.greenComponent), Float(n.blueComponent))
                }, supportsOpacity: false
            ).labelsHidden()
        }
    }
}
struct Choice: View {
    let label: String; @Binding var v: Int; let names: [String]
    init(_ l: String, _ v: Binding<Int>, _ n: [String]) { label = l; _v = v; names = n }
    var body: some View {
        Row(label) {
            Picker(label, selection: $v) { ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) } }
                .labelsHidden()
        }
    }
}
/// A part of a panel that opens and closes, and stays as people leave it. Several of them can share a card.
struct Fold<C: View>: View {
    let title: String; @AppStorage private var open: Bool; @ViewBuilder var content: C
    init(_ t: String, open: Bool = true, @ViewBuilder _ c: () -> C) {
        title = t; _open = AppStorage(wrappedValue: open, "section." + t); content = c()
    }
    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            // an empty row, because without it the title touches the first setting
            Color.clear.frame(height: 0).accessibilityHidden(true)
            Group { content }.padding(.trailing, Space.hairline)
        } label: {
            Text(title).font(.heading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                .onTapGesture { withAnimation { open.toggle() } }
        }.padding(.trailing, -Space.hairline)
    }
}
/// A fold with a card of its own.
struct Section2<C: View>: View {
    let title: String, open: Bool; @ViewBuilder var content: C
    init(_ t: String, open: Bool = true, @ViewBuilder _ c: () -> C) { title = t; self.open = open; content = c() }
    var body: some View { Section { Fold(title, open: open) { content } } }
}
/// Points 0...1 edited by dragging; used for time curves and the terrain height filter.
struct CurveEditor: View {
    @Binding var c: [Float]; var label = "Curve"
    var body: some View {
        GeometryReader { g in
            ZStack {
                Path { p in
                    for i in 1..<4 {
                        let k = CGFloat(i) / 4; p.move(to: CGPoint(x: k * g.size.width, y: 0));
                        p.addLine(to: CGPoint(x: k * g.size.width, y: g.size.height));
                        p.move(to: CGPoint(x: 0, y: k * g.size.height));
                        p.addLine(to: CGPoint(x: g.size.width, y: k * g.size.height))
                    }
                }.stroke(.separator);
                Path { p in
                    for i in 0...80 {
                        let x = Float(i) / 80,
                            q = CGPoint(x: CGFloat(x) * g.size.width, y: CGFloat(1 - curveValue(c, x)) * g.size.height)
                        ; i == 0 ? p.move(to: q) : p.addLine(to: q)
                    }
                }.stroke(Color.accentColor, lineWidth: 2)
                ForEach(c.indices, id: \.self) { i in
                    Circle().fill(.white).stroke(Color.accentColor, lineWidth: 2)
                        .frame(width: Size.mark, height: Size.mark).position(
                            x: CGFloat(i) / CGFloat(max(1, c.count - 1)) * g.size.width,
                            y: CGFloat(1 - c[i]) * g.size.height)
                }
            }
            .contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 0).onChanged { d in
                    let i = max(
                        0, min(c.count - 1, Int((d.location.x / g.size.width * CGFloat(c.count - 1)).rounded())));
                    c[i] = Float(max(0, min(1, 1 - d.location.y / g.size.height)))
                })
        }.padding(Space.s).background(
            .quaternary, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
        )
        .accessibilityLabel(label).accessibilityChildren {
            ForEach(c.indices, id: \.self) { i in
                Slider(value: $c[i], in: 0...1) { Text("\(label), point \(i + 1) of \(c.count)") }
            }
        }
    }
}

/// Small preview pictures, rendered once each and remembered.
final class Thumbs: @unchecked Sendable {
    static let shared = Thumbs(); private let q = DispatchQueue(label: "app.talus.thumbs", qos: .utility);
    private let cache: NSCache<NSString, CGImage> = {
        let c = NSCache<NSString, CGImage>(); c.countLimit = 800; return c
    }()
    func get(_ key: String) -> CGImage? { cache.object(forKey: key as NSString) }
    func make(_ key: String, _ size: Int, _ s: @escaping () -> Scene) async -> CGImage? {
        if let i = get(key) { return i };
        return await withCheckedContinuation { k in
            q.async {
                if let i = self.get(key) { k.resume(returning: i); return };
                let i = try? Renderer.shared.get().image(s(), width: size, height: size, samples: 6);
                if let i { self.cache.setObject(i, forKey: key as NSString) }; k.resume(returning: i)
            }
        }
    }
    static func key<T: Encodable>(_ v: T) -> String {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys;
        return (try? e.encode(v)).map { "\(String(decoding: $0, as: UTF8.self).hashValue)" } ?? UUID().uuidString
    }
}
struct Thumb: View {
    let key: String, size: CGFloat, scene: () -> Scene; @State private var image: CGImage?
    init(_ key: String, _ size: CGFloat = Size.tile, _ s: @escaping () -> Scene) {
        self.key = key; self.size = size; scene = s; _image = State(initialValue: Thumbs.shared.get(key))
    }
    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary);
            if let i = image { Image(decorative: i, scale: 1).resizable().transition(.opacity) }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .task(
                id: key
            ) { image = await Thumbs.shared.make(key, Int(size * 2), scene) }
    }
}
enum Stage {
    static func material(_ m: Material, _ pictures: [Picture] = [], kind: Kind = .sphere) -> Scene {
        var s = Scene(); s.pictures = pictures; var o = Object(kind); o.material = m;
        if kind == .plane { o.xf.scale = V3(1, 1, 1); o.xf.pos.y = -9 };
        if kind == .cube { o.xf.rot = V3(0, 35, 0); o.xf.scale = V3(15, 15, 15) };
        var g = Object(.plane, "g", Xform(pos: V3(0, -10.2, 0), scale: V3(1, 1, 1)));
        g.material = Material("g") {
            $0.v.diffuseColor = V3(0.45, 0.45, 0.47); $0.v.ambientColor = V3(0.45, 0.45, 0.47)
        }; s.objects = kind == .plane ? [o] : [o, g]; s.camera.v.pos = V3(0, 9, -46); s.camera.v.fov = 32;
        s.camera.look(at: V3(0, -0.5, 0)); s.sky.v.azimuth = 215; s.sky.v.altitude = 42; return s
    }
    static func texture(_ t: Texture, _ pictures: [Picture] = []) -> Scene {
        var s = Scene(); s.pictures = pictures; var o = Object(.square, "t", Xform(rot: V3(-90, 0, 0)));
        o.material = Material("t") { m in
            m.use(0, t, [.diffuseColor, .ambientColor]); m.v.diffusion = 0; m.v.ambience = 1
        }; s.objects = [o]; s.sky.mode = 3; s.sky.v.ambient = V3(1, 1, 1); s.sky.v.hazeAmount = 0;
        s.camera.v.pos = V3(0, 0, -40); s.camera.v.pitch = 0; s.camera.v.fov = 2 * atan(Float(0.25)) / deg; return s
    }
    static func land(_ f: LandForm) -> Scene {
        var s = Scene(), o = Object(.terrain, "l", Xform(scale: V3(40, f == .hills || f == .dunes ? 20 : 14, 40)));
        o.terrain = .make(f, n: 96, seed: 4); o.material = Presets.materials[0].items[0]; s.objects = [o];
        s = object(s); s.camera.v.fov = 24; return s
    }
    static func sky(_ k: Sky) -> Scene {
        var s = Scene.starter(); s.sky = k; s.camera.v.pitch = 12; s.camera.v.fov = 80;
        if k.v.altitude < 25 && k.v.altitude > -10 { s.camera.v.yaw = k.v.azimuth - 25 }; return s
    }
    static func object(_ s: Scene) -> Scene {
        var s = s;
        let w = s.worlds(),
            b = s.objects.filter { $0.kind != .plane && $0.kind != .light }.map { s.bounds($0, w) }.filter {
                $0.0.x.isFinite
            }
        ; guard let f = b.first else { return s };
        let lo = b.map(\.0).reduce(f.0, simd_min), hi = b.map(\.1).reduce(f.1, simd_max), c = (lo + hi) / 2;
        s.camera.v.fov = 34; s.camera.v.pos = c + normalize(V3(0.5, 0.45, -1)) * max(1, length(hi - lo)) * 1.85;
        s.camera.look(at: c); s.sky.v.azimuth = 215; s.sky.v.hazeAmount = 0; return s
    }
}
/// Renders a scene continuously at the size it is given.
struct LivePreview: View {
    var scene: Scene, samples = 12; @State private var image: CGImage?;
    @State private var live = LiveRenderer("preview"); @Environment(\.displayScale) private var scale
    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black.opacity(0.4); if let i = image { Image(decorative: i, scale: scale).resizable() }
            }.onAppear { go(g.size) }.onChange(of: scene) { go(g.size) }.onChange(of: g.size) { _, n in go(n) }
                .onDisappear { live.stop() }
        }.clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
    }
    func go(_ s: CGSize) {
        guard s.width > 8, s.height > 8 else { return };
        live.start(
            scene, view: Viewpoint(scene.camera), width: Int(s.width * scale), height: Int(s.height * scale),
            samples: samples
        ) { r, _ in if case .success(let i) = r { image = i } }
    }
}

/// The user's own presets, kept in Application Support as one readable file per kind.
final class Library<T: Codable>: ObservableObject {
    struct Item: Codable, Identifiable {
        var id: UUID, name: String, group: String, value: T;
        init(name: String, group: String, value: T) {
            id = UUID(); self.name = name; self.group = group; self.value = value
        }
    }
    @Published private(set) var items: [Item] = []; private let url: URL; @Published var error: String? = nil
    init(_ file: String) {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Talus");
        url = d.appendingPathComponent(file + ".json"); read()
    }
    private func read() {
        guard let data = try? Data(contentsOf: url) else { return }
        // Talus wrote this file, so it has no size budget: a large library must not look damaged. Each damaged copy gets its own name.
        do { items = try JSONDecoder().decode([Item].self, from: data) } catch {
            let kept = url.deletingPathExtension().appendingPathExtension(
                "damaged-\(Int(Date().timeIntervalSince1970)).json");
            try? FileManager.default.moveItem(at: url, to: kept);
            self.error = "The preset file could not be read. It was kept as \(kept.lastPathComponent)."
        }
    }
    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true);
            try JSONEncoder().encode(items).write(to: url, options: .atomic)
        } catch { self.error = "The preset could not be saved: \(error.localizedDescription)" }
    }
    func add(_ n: String, _ v: T, group: String = "My Presets") {
        items.append(Item(name: n, group: group, value: v)); save()
    }
    func add(_ l: [(String, T)], group: String) {
        items += l.map { Item(name: $0.0, group: group, value: $0.1) }; save()
    }
    func delete(_ i: UUID) { items.removeAll { $0.id == i }; save() }
    @MainActor func export() {
        guard let u = Panels.save("Presets", "json") else { return };
        do { try JSONEncoder().encode(items).write(to: u) } catch { self.error = error.localizedDescription }
    }
    func load(_ d: Data, group: String) throws {
        let n = try Scene.decoder().decode([Item].self, from: d);
        items += n.map { Item(name: $0.name, group: group, value: $0.value) }; save()
    }
    var groups: [String] { items.reduce(into: []) { if !$0.contains($1.group) { $0.append($1.group) } } }
}
enum Libraries {
    static let materials = Library<Material>("materials"), skies = Library<Sky>("skies"),
        textures = Library<Texture>("textures"), objects = Library<Scene>("objects")
}

@MainActor enum Panels {
    static func save(_ name: String, _ ext: String) -> URL? {
        let p = NSSavePanel(); p.nameFieldStringValue = name + "." + ext;
        if let t = UTType(filenameExtension: ext) { p.allowedContentTypes = [t] };
        return p.runModal() == .OK ? p.url : nil
    }
    static func open(_ ext: [String], many: Bool = false) -> [URL] {
        let p = NSOpenPanel(); p.allowsMultipleSelection = many;
        p.allowedContentTypes = ext.compactMap { UTType(filenameExtension: $0) };
        return p.runModal() == .OK ? p.urls : []
    }
    static func folder(_ prompt: String) -> URL? {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true;
        p.prompt = prompt; return p.runModal() == .OK ? p.url : nil
    }
}
/// A question or a task over the window: its name, its settings, and the button that does it.
struct SheetFrame<C: View>: View {
    let title: String; var width = Size.sheet, height: CGFloat? = nil, confirm = "Done", ready = true
    let cancel: () -> Void, done: () -> Void
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.dialogTitle).padding([.top, .horizontal], Space.xl)
            content.frame(maxWidth: .infinity, maxHeight: height == nil ? nil : .infinity)
            if height != nil { Divider() }
            HStack(spacing: Space.s) {
                Spacer(); Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button(confirm, action: done).keyboardShortcut(.defaultAction).disabled(!ready)
            }.padding(.horizontal, Space.xl).padding(.bottom, height == nil ? Space.xl : Space.l)
                .padding(.top, height == nil ? Space.s : Space.l)
        }.frame(width: width, height: height).fixedSize(horizontal: false, vertical: height == nil)
    }
}
