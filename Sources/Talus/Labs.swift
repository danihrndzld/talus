import SwiftUI
import TalusCore
import simd

// MARK: sky
enum SkyTools {
    static func randomize(_ k: inout Sky) {
        func c(_ lo: Float, _ hi: Float) -> V3 { V3(.random(in: lo...hi), .random(in: lo...hi), .random(in: lo...hi)) };
        let s = k; k = Sky("Random"); k.cumulusTexture = s.cumulusTexture; k.stratusTexture = s.stratusTexture
        k.v.azimuth = .random(in: -180...180); k.v.altitude = .random(in: 2...75); k.v.skyColor = c(0.05, 0.75);
        k.v.horizonColor = c(0.35, 1); k.v.haloColor = c(0.4, 1);
        k.v.sunColor = V3(1, .random(in: 0.7...1), .random(in: 0.5...1)); k.v.hazeColor = k.v.horizonColor;
        k.v.hazeAmount = .random(in: 0...0.7); k.v.fogAmount = Bool.random() ? 0 : .random(in: 0...0.4);
        k.v.cloudCover = .random(in: 0.1...0.8); k.v.cloudFrequency = .random(in: 0.4...2.5);
        k.v.cloudAmplitude = .random(in: 0.1...0.9); k.v.cloudTurbulence = .random(in: 0.1...0.9);
        k.cumulus = .random(); k.stratus = .random()
    }
    static func f(_ m: Model, _ t: String, _ k: WritableKeyPath<Scene, Float>, _ r: ClosedRange<Float> = 0...1)
        -> some View
    { Num(t, m.bind(k, t), r) }
    @ViewBuilder static func sun(_ m: Model) -> some View {
        Toggle("Sunlight", isOn: m.bind(\.sky.sunOn, "Sunlight"))
        Row("Position") {
            SunDial(az: m.bind(\.sky.v.azimuth, "Sun Direction"), alt: m.bind(\.sky.v.altitude, "Sun Direction"))
                .frame(width: Size.bigTile, height: Size.bigTile)
        }
        f(m, "Direction", \.sky.v.azimuth, -180...180); f(m, "Height", \.sky.v.altitude, -90...90)
        Toggle("Turn with camera", isOn: m.bind(\.sky.linkSun, "Link Sun"))
        Tint("Sun color", m.bind(\.sky.v.sunColor, "Sun Color")); f(m, "Disc size", \.sky.v.sunDisc, 0...6)
        f(m, "Glow", \.sky.v.sunGlow, 0...2); Tint("Glow color", m.bind(\.sky.v.haloColor, "Glow Color"))
        f(m, "Shadow strength", \.sky.v.shadows); Tint("Ambient light", m.bind(\.sky.v.ambient, "Ambient"))
    }
    @ViewBuilder static func night(_ m: Model) -> some View {
        f(m, "Moon phase", \.sky.v.moonPhase); f(m, "Moon size", \.sky.v.moonSize, 0.2...8)
        f(m, "Edge softness", \.sky.v.moonSoftness); f(m, "Earthshine", \.sky.v.earthshine)
        f(m, "Horizon illusion", \.sky.v.horizonIllusion); f(m, "Stars", \.sky.v.stars, 0...2)
        f(m, "Comets", \.sky.v.comets); f(m, "Ring", \.sky.v.ring)
        f(m, "Ring radius", \.sky.v.ringRadius, 0.05...1)
        Toggle("Second ring", isOn: m.bind(\.sky.secondaryRing, "Second Ring")); f(m, "Rainbow", \.sky.v.rainbow)
        f(m, "Rainbow radius", \.sky.v.rainbowRadius, 0.2...1.4)
    }
    @ViewBuilder static func air(_ m: Model) -> some View {
        Choice("Mode", m.bind(\.sky.mode, "Sky Mode"), skyModes)
        Tint("Sky color", m.bind(\.sky.v.skyColor, "Sky Color"))
        Tint("Horizon color", m.bind(\.sky.v.horizonColor, "Horizon Color")); f(m, "Haze", \.sky.v.hazeAmount)
        f(m, "Haze height", \.sky.v.hazeHeight, 0...100); f(m, "Sun tints haze", \.sky.v.hazeBlend)
        Tint("Haze color", m.bind(\.sky.v.hazeColor, "Haze Color"))
        Vec("Color fade", m.bind(\.sky.v.colorPerspective, "Color Fade")); f(m, "Fog", \.sky.v.fogAmount)
        f(m, "Fog height", \.sky.v.fogHeight, 0...100); f(m, "Sun tints fog", \.sky.v.fogBlend)
        f(m, "Fog patches", \.sky.v.fogTurbulence); Tint("Fog color", m.bind(\.sky.v.fogColor, "Fog Color"))
        Toggle("Volumetric air (slow)", isOn: m.bind(\.sky.volumetricWorld, "Volumetric Air"))
        if m.shown.sky.volumetricWorld { f(m, "Air density", \.sky.v.volumetric) }
    }
    @ViewBuilder static func clouds(_ m: Model) -> some View {
        Toggle("Stratus (high, streaked)", isOn: m.bind(\.sky.stratus, "Stratus"))
        Tint("Stratus color", m.bind(\.sky.v.stratusColor, "Stratus Color"))
        gel("Stratus texture", m, \.sky.stratusTexture)
        Toggle("Cumulus (low, puffy)", isOn: m.bind(\.sky.cumulus, "Cumulus"))
        Tint("Cumulus color", m.bind(\.sky.v.cumulusColor, "Cumulus Color"))
        gel("Cumulus texture", m, \.sky.cumulusTexture); f(m, "Cover", \.sky.v.cloudCover)
        f(m, "Height", \.sky.v.cloudHeight, 40...1500); f(m, "Frequency", \.sky.v.cloudFrequency, 0.05...6)
        f(m, "Contrast", \.sky.v.cloudAmplitude); f(m, "Turbulence", \.sky.v.cloudTurbulence)
        f(m, "Wind speed", \.sky.v.windSpeed, 0...50); f(m, "Shape over time", \.sky.v.cloudMorph, 0...20)
        Toggle("Move with camera", isOn: m.bind(\.sky.linkClouds, "Link Clouds"))
    }
    static func gel(_ t: String, _ m: Model, _ k: WritableKeyPath<Scene, Texture?>) -> some View {
        Row(t) {
            HStack(spacing: Space.s) {
                if let q = m.shown[keyPath: k] {
                    TextureButton(
                        model: m,
                        texture: Binding {
                            q
                        } set: { n in
                            m.edit(t, live: true) { $0[keyPath: k] = n }
                        });
                    Button("Default") { m.edit(t) { $0[keyPath: k] = nil } }
                } else {
                    Button("Use Texture") { m.edit(t) { $0[keyPath: k] = Presets.textures.last!.items[0] } }
                }
            }
        }
    }
}
// MARK: materials
struct TextureButton: View {
    @ObservedObject var model: Model; @Binding var texture: Texture; @State private var editing = false
    var body: some View {
        Button {
            editing = true
        } label: {
            Thumb("t" + Thumbs.key(texture), Size.bar) { [t = texture, p = model.scene.pictures] in Stage.texture(t, p)
            }
        }.buttonStyle(.plain).help("Edit \(texture.name)").accessibilityLabel("Edit texture \(texture.name)").sheet(
            isPresented: $editing
        ) { TextureLab(model: model, texture: $texture) }
    }
}
struct MaterialEditor: View {
    @ObservedObject var model: Model; @Binding var m: Material; @State private var shape = Kind.sphere
    static let names = ["A", "B", "C", "D"]
    var textured: [Int] { m.slots.indices.filter { m.slots[$0] != nil } }
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                LivePreview(scene: Stage.material(m, model.scene.pictures, kind: shape), samples: 24)
                    .aspectRatio(1, contentMode: .fit).padding([.top, .horizontal], Space.l)
                Fields(.editor) {
                    Section {
                        Picker("Preview on", selection: $shape) {
                            ForEach([Kind.sphere, .cube, .cylinder, .plane]) { Text($0.rawValue.capitalized).tag($0) }
                        }
                    }
                    Section {
                        TextField("Name", text: $m.name)
                        Picker("Kind", selection: $m.volume) {
                            Text("Surface").tag(false); Text("Volume").tag(true)
                        }.pickerStyle(.segmented)
                        Choice("Shading", $m.mode, m.volume ? volumeModes : surfaceModes)
                    }
                    Section {
                        Toggle("Receive shadows", isOn: $m.receiveShadows)
                        Toggle("Cast shadows", isOn: $m.castShadows); Toggle("Self shadows", isOn: $m.selfShadows)
                        Toggle("Additive", isOn: $m.additive); Toggle("Blur with distance", isOn: $m.distanceBlur)
                        Toggle("Blend with altitude", isOn: $m.blendAltitude)
                        Toggle("Blend with distance", isOn: $m.blendDistance)
                        if m.volume { Num("Edge", $m.v.edge); Num("Quality", $m.v.quality) }
                        Num("Fuzzy factor", $m.v.fuzzy, 0...4)
                    }
                    Section {
                        HStack(spacing: Space.s) {
                            Button("Add to Library") { Libraries.materials.add(m.name, m) }
                            Button("Reset") { m = Material() }
                        }
                    }
                }
            }.frame(width: Size.panel)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(spacing: Space.s) {
                        Button("Add Texture", systemImage: "plus") {
                            if let i = m.slots.firstIndex(where: { $0 == nil }) {
                                m.slots[i] = TexSlot(Presets.textures[0].items[0])
                            }
                        }.disabled(!m.slots.contains { $0 == nil })
                        Button("Randomize Textures", systemImage: "dice", action: randomize)
                            .help("Replaces textures A and B, and colors the material with them")
                    }
                    if !textured.isEmpty {
                        HStack(alignment: .top, spacing: Space.m) { ForEach(textured, id: \.self) { slot($0) } }
                    }
                    Text(
                        textured.isEmpty
                            ? "Add a texture to let it drive the channels below."
                            : "Each channel uses its value or color unless a texture is chosen. Choose A and B to mix them by altitude, or A, B and C to mix A and B by the alpha of C."
                    ).font(.small).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: Space.s) {
                        GridRow {
                            Text("Color").font(.heading); Text("");
                            ForEach(textured, id: \.self) { Text(Self.names[$0]).foregroundStyle(.secondary) }
                        }
                        ForEach(Channel.allCases.filter(\.isColor)) { row($0) }
                        Text("Value").font(.heading).padding(.top, Space.m)
                        ForEach(Channel.allCases.filter { !$0.isColor && (m.volume || $0 != .density) }) { row($0) }
                    }
                }.padding(Space.l)
            }.controlSize(.small)
        }
    }
    private func randomize() {
        var r = SplitMix(.random(in: 0...(.max))), n = m
        for i in 0..<2 { n.slots[i] = TexSlot(.random(&r)) }
        n.sources[Channel.diffuseColor.rawValue] = 1; n.sources[Channel.ambientColor.rawValue] = 1
        n.sources[Channel.bump.rawValue] = 2; n.v.bump = .random(in: 0...1); m = n
    }
    @ViewBuilder func row(_ c: Channel) -> some View {
        GridRow {
            Text(c.label);
            if c.isColor {
                Tint(
                    "",
                    Binding {
                        m.v[color: c]
                    } set: {
                        m.v[color: c] = $0
                    }
                ).labelsHidden().accessibilityLabel(c.label)
            } else {
                Num(
                    "",
                    Binding {
                        m.v[c]
                    } set: {
                        m.v[c] = $0
                    }, c.range
                ).frame(maxWidth: .infinity)
            }
            ForEach(textured, id: \.self) { i in
                Toggle(
                    "",
                    isOn: Binding {
                        m.sources[c.rawValue] >> i & 1 == 1
                    } set: { on in
                        m.sources[c.rawValue] = on ? m.sources[c.rawValue] | 1 << i : m.sources[c.rawValue] & ~(1 << i)
                    }
                ).labelsHidden().accessibilityLabel(
                    "\(c.label) uses texture \(Self.names[i])")
            }
        }
    }
    func slot(_ i: Int) -> some View {
        GroupBox(Self.names[i]) {
            if let q = m.slots[i] {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.s) {
                        TextureButton(
                            model: model,
                            texture: Binding {
                                m.slots[i]?.texture ?? q.texture
                            } set: {
                                m.slots[i]?.texture = $0
                            })
                        Text(q.texture.name).font(.small).lineLimit(2); Spacer(minLength: 0)
                        Menu {
                            Toggle("Symmetric tiling", isOn: s(i, \.symmetric, false))
                            Toggle("Decal", isOn: s(i, \.decal, false))
                            Toggle("Centered", isOn: s(i, \.centered, false))
                            Toggle("Alpha scale", isOn: s(i, \.alphaScale, false)); Divider()
                            Button("Remove Texture") { m.slots[i] = nil }
                        } label: {
                            Image(systemName: "ellipsis")
                        }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(ToolStyle(height: Size.control))
                            .fixedSize().help("Texture options").accessibilityLabel("Texture options")
                    }
                    Picker("Mapping", selection: s(i, \.mapping, 0)) {
                        ForEach(mappingModes.indices, id: \.self) { Text(mappingModes[$0]).tag($0) }
                    }.labelsHidden().wide().accessibilityLabel("Mapping")
                    small(
                        "Scale",
                        Binding {
                            m.slots[i]?.xf.scale ?? V3(1, 1, 1)
                        } set: {
                            m.slots[i]?.xf.scale = $0
                        });
                    small("Rotation", s(i, \.xf.rot, V3())); small("Position", s(i, \.xf.pos, V3()))
                }
            }
        }.frame(maxWidth: 240)
    }
    func small(_ t: String, _ b: Binding<V3>) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(t).font(.small).foregroundStyle(.secondary).accessibilityHidden(true)
            HStack(spacing: Space.xs) {
                ForEach(0..<3, id: \.self) { a in
                    TextField(
                        t,
                        value: Binding {
                            b.wrappedValue[a]
                        } set: {
                            b.wrappedValue[a] = $0
                        }, format: .number.precision(.fractionLength(0...2))
                    ).textFieldStyle(.roundedBorder).help("\(t) \(["X", "Y", "Z"][a])").accessibilityLabel(
                        "\(t) \(["X", "Y", "Z"][a])")
                }
            }
        }
    }
    func s<T>(_ i: Int, _ k: WritableKeyPath<TexSlot, T>, _ d: T) -> Binding<T> {
        Binding {
            m.slots[i]?[keyPath: k] ?? d
        } set: {
            m.slots[i]?[keyPath: k] = $0
        }
    }
}
struct TextureLab: View {
    @ObservedObject var model: Model; @Binding var texture: Texture; @State private var t: Texture;
    @ObservedObject private var mine = Libraries.textures; @Environment(\.dismiss) private var dismiss
    @State private var part = 0
    init(model: Model, texture: Binding<Texture>) {
        self.model = model; _texture = texture; _t = State(initialValue: texture.wrappedValue)
    }
    var body: some View {
        SheetFrame(
            title: "Texture Editor", width: 760, height: 720, cancel: { dismiss() },
            done: {
                texture = t; dismiss()
            }
        ) {
            HStack(spacing: 0) {
                whole.frame(width: 272); Divider()
                VStack(spacing: 0) {
                    parts.padding([.top, .horizontal], Space.l); if t.components.indices.contains(part) { form(part) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }.padding(.horizontal, Space.s)
        }.onChange(of: t.components.count) { old, new in part = new > old ? new - 1 : min(part, new - 1) }
    }
    /// The texture as a whole, and the ones to start from.
    private var whole: some View {
        VStack(spacing: 0) {
            LivePreview(scene: Stage.texture(t, model.scene.pictures), samples: 4).aspectRatio(1, contentMode: .fit)
                .padding([.top, .horizontal], Space.l)
            Fields(.editor) {
                Section {
                    TextField("Name", text: $t.name)
                    Picker("Picture", selection: $t.picture) {
                        Text("None").tag(UUID?.none)
                        ForEach(model.scene.pictures) { Text($0.name).tag(UUID?.some($0.id)) }
                    }.help("Use a picture in place of the first component")
                    Toggle("Invert alpha", isOn: $t.invertAlpha)
                    HStack(spacing: Space.s) {
                        Button("Randomize") {
                            var r = SplitMix(.random(in: 0...(.max))); t = .random(&r)
                        }
                        Button("Add to Library") { mine.add(t.name, t) }
                    }
                }
                Section2("Library") {
                    LazyVGrid(columns: Tile.columns(Size.tile), spacing: Space.m) {
                        ForEach(mine.items) { i in
                            pick(i.value).contextMenu { Button("Delete", role: .destructive) { mine.delete(i.id) } }
                        }
                        ForEach(Presets.textures) { g in ForEach(g.items) { pick($0) } }
                    }
                }
            }
        }
    }
    private var parts: some View {
        HStack(spacing: Space.s) {
            Picker("Component", selection: $part) {
                ForEach(t.components.indices, id: \.self) { Text("Component \($0 + 1)").tag($0) }
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
            Spacer()
            Button("Add", systemImage: "plus") {
                t.components.append(
                    TexComponent(Noise(.gradient, 6, octaves: 4), [V3(0, 0, 0), V3(0.5, 0.5, 0.5), V3(1, 1, 1)]))
            }.disabled(t.components.count > 2).help("Add a component, up to three")
            Button("Remove", systemImage: "minus") { t.components.remove(at: part) }
                .disabled(t.components.count < 2).help("Remove this component")
        }.controlSize(.small)
    }
    private func pick(_ x: Texture) -> some View {
        Button {
            t = x
        } label: {
            Tile(x.name, "t" + Thumbs.key(x)) { [p = model.scene.pictures] in Stage.texture(x, p) }
        }.buttonStyle(.plain)
    }
    private func b<T>(_ i: Int, _ k: WritableKeyPath<TexComponent, T>) -> Binding<T> {
        Binding {
            t.components.indices.contains(i) ? t.components[i][keyPath: k] : TexComponent()[keyPath: k]
        } set: {
            if t.components.indices.contains(i) { t.components[i][keyPath: k] = $0 }
        }
    }
    private func form(_ i: Int) -> some View {
        let c = t.components[i]
        return Fields(.editor) {
            Section {
                HStack(spacing: Space.l) {
                    Thumb("c" + Thumbs.key(c), Size.bigTile) { Stage.texture(Texture("c", [c])) }
                    VStack(alignment: .leading, spacing: Space.s) {
                        Toggle("Color", isOn: b(i, \.outColor)); Toggle("Alpha", isOn: b(i, \.outAlpha))
                        Toggle("Bump", isOn: b(i, \.outBump))
                    }.toggleStyle(.checkbox)
                }
                if i == 1 { Choice("Mix with 1", $t.blend1, blendNames) }
                if i == 2 { Choice("Mix with 1 and 2", $t.blend2, blendNames) }
            }
            Section2("Noise") { noise(b(i, \.noise)) }
            Section2("Phase") {
                Num("Amount", b(i, \.phaseAmount), 0...2); if c.phaseAmount > 0 { noise(b(i, \.phase)) }
            }
            Section2("Filter") {
                Choice("Kind", b(i, \.filter), filterNames)
                if c.filter > 0 {
                    Num("A", b(i, \.a), -10...10); Num("B", b(i, \.b), -10...10); Num("C", b(i, \.c), -10...10)
                }
                Num("Bump height", b(i, \.bump), -4...4)
            }
            Section2("Colors") {
                Choice("Kind", b(i, \.colorMode), colorModes)
                ForEach(0..<min(3, c.colors.count), id: \.self) { Tint("Color \($0 + 1)", b(i, \.colors[$0])) }
            }
        }
    }
    @ViewBuilder private func noise(_ v: Binding<Noise>) -> some View {
        Picker("Kind", selection: v.type) { ForEach(NoiseType.allCases) { Text($0.label).tag($0) } }
        Choice("Mode", v.mode, noiseModes); Count("Octaves", v.octaves, 1...10)
        Picker("Dimensions", selection: v.dims) { ForEach(1..<4) { Text("\($0)D").tag($0) } }.pickerStyle(.segmented)
        Vec("Frequency", v.freq); Vec("Angle", v.angle)
    }
}

// MARK: terrain
struct TerrainEditor: View {
    @ObservedObject var model: Model; let id: UUID, t: Terrain
    /// The land as it was when the editor opened.
    @State private var original: Terrain; @Kept("brush.amount") private var amount: Float = 0.5;
    @Kept("brush.radius") private var radius: Float = 0.08; @Kept("brush.soft") private var soft: Float = 0.6;
    @Kept("brush.flow") private var flow: Float = 0.25; @Kept("brush.level") private var level: Float = 0.6;
    @AppStorage("brush.mode") private var mode = Terrain.PaintMode.raise;
    @State private var curve: [Float] = [0, 0.25, 0.5, 0.75, 1]; @State private var color = true;
    @State private var picture: Terrain?; @State private var mix: Float = 0.5;
    @State private var blend = 0; @State private var error: String?
    init(model: Model, id: UUID, t: Terrain) {
        self.model = model; self.id = id; self.t = t; _original = State(initialValue: t)
    }
    func act(_ name: String, live: Bool = false, _ f: (inout Terrain) -> Void) {
        var n = t; f(&n); model.edit(name, live: live) { $0[id]?.terrain = n }
    }
    func bind<T>(_ k: WritableKeyPath<Terrain, T>, _ name: String) -> Binding<T> {
        Binding {
            t[keyPath: k]
        } set: { v in
            act(name, live: true) { $0[keyPath: k] = v }
        }
    }
    var preview: Scene {
        var s = Scene(); var o = Object(.terrain, "t", model.primary?.xf ?? Xform(scale: V3(120, 36, 120)));
        o.xf.pos = .zero; o.xf.rot = V3(0, 0, 0); o.terrain = t.n > 512 ? t.resized(512) : t;
        o.material = model.primary?.material ?? Material(); s.objects = [o]; s.sky.v.hazeAmount = 0;
        s.sky.v.azimuth = 230; s.camera.v.fov = 34; let r = length(o.xf.scale);
        s.camera.v.pos = V3(0.35, 0.5, -0.95) * r * 0.98; s.camera.look(at: V3(0, -0.02 * r, 0)); return s
    }
    var body: some View {
        HStack(spacing: 0) {
            effects.frame(width: Size.panel + Space.xxl); Divider()
            VStack(spacing: Space.l) {
                HeightCanvas(
                    t: t, color: color,
                    paint: { p in
                        model.holding = true
                        act(mode == .unpaint ? "Restore Land" : "\(mode.rawValue) Land", live: true) {
                            $0.paint(
                                at: p, radius: radius, softness: soft, flow: flow, level: level, mode: mode,
                                original: original.n == t.n ? original.h : nil)
                        }
                    }, end: { model.holding = false }
                ).aspectRatio(1, contentMode: .fit)
                BrushPicker(mode: $mode)
                Grid(horizontalSpacing: Space.l, verticalSpacing: Space.s) {
                    GridRow {
                        Num("Brush size", $radius, 0.005...0.5); Num("Softness", $soft)
                    }
                    GridRow {
                        Num("Flow", $flow); Num("Level", $level)
                    }
                }.controlSize(.small)
            }.padding(Space.l).frame(minWidth: 352, maxHeight: .infinity, alignment: .top); Divider()
            settings.frame(width: Size.panel)
        }
    }
    private var effects: some View {
        Fields(.editor) {
            Section2("New Land") {
                LazyVGrid(columns: Tile.columns(Size.tile), spacing: Space.l) {
                    ForEach(LandForm.allCases) { f in
                        Button {
                            act("New Land") { make(f, &$0) }
                        } label: {
                            Tile(f.rawValue, "land" + f.rawValue) { Stage.land(f) }
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, Space.xs)
            }
            Section { Num("Strength", $amount).help("How much the effects below change the land") }
            ForEach(TerrainTool.sections, id: \.0) { n, l in
                Section2(n, open: n == "Generate" || n == "Shape") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 0), GridItem(.flexible())], spacing: 0) {
                        ForEach(l) { k in
                            EffectButton(tool: k) {
                                act(k.rawValue) { $0.apply(k, amount: amount, seed: .random(in: 1...99999)) }
                            }
                        }
                    }
                }
            }
        }
    }
    private var settings: some View {
        VStack(spacing: 0) {
            LivePreview(scene: preview, samples: 6).frame(height: 192).padding([.top, .horizontal], Space.l)
            Fields(.editor) {
                Section {
                    Picker(
                        "Resolution",
                        selection: Binding {
                            t.n
                        } set: { n in
                            act("Resolution") { $0 = $0.resized(n) }
                        }
                    ) {
                        ForEach(Array(Set([16, 32, 64, 128, 256, 512, 1024, 2048, t.n])).sorted(), id: \.self) {
                            Text("\($0) × \($0)").tag($0)
                        }
                    }
                    Num("Clip below", bind(\.clipLow, "Clip Below")); Num("Clip above", bind(\.clipHigh, "Clip Above"))
                    Toggle("Smooth", isOn: bind(\.smooth, "Smooth"))
                    Toggle("Solid", isOn: bind(\.solid, "Solid"))
                    Toggle("Mirrored lattice", isOn: bind(\.lattice, "Mirrored Lattice"))
                    Toggle("Color by altitude", isOn: $color)
                    Button("Revert to Original") { act("Revert Land") { $0 = original } }.disabled(t == original)
                        .help("Brings back the land from when this window opened")
                }
                Section2("Height Filter") {
                    CurveEditor(c: $curve, label: "Height filter").frame(height: 112).padding(.vertical, Space.xs)
                    HStack(spacing: Space.s) {
                        Button("Apply") {
                            act("Height Filter") {
                                $0.filter((0...256).map { curveValue(curve, Float($0) / 256) }, blend: amount)
                            }
                        }; Spacer()
                        Button("Linear") { curve = [0, 0.25, 0.5, 0.75, 1] }
                        Button("Stepped") { curve = [0, 0, 0.3, 0.3, 0.65, 0.65, 1, 1] }
                    }
                }
                Section2("Mix With Picture", open: false) {
                    Button("Choose Picture…") {
                        guard let u = Panels.open(Formats.heightIn).first else { return };
                        do { picture = try Formats.readHeights(u, size: t.n) } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    if picture != nil {
                        Choice(
                            "Mode", $blend, ["Mix", "Add", "Subtract", "Multiply", "Highest", "Lowest", "Difference"])
                        Num("Strength", $mix)
                        HStack(spacing: Space.s) {
                            Button("Combine") { act("Combine With Picture", combine) }
                            Button("Replace") { act("Replace With Picture") { $0.h = picture!.resized($0.n).h } }
                        }
                    }
                }
                Section {
                    HStack(spacing: Space.s) {
                        Button("Export Heights…") { export(heights: true) }
                        Button("Export Mesh…") { export(heights: false) }
                    }
                    if let e = error { Text(e).foregroundStyle(Color.danger) }
                }
            }
        }
    }
    /// New heights; the outline and the other settings stay.
    func make(_ f: LandForm, _ t: inout Terrain) {
        let old = t; t = .make(f, n: old.n, seed: .random(in: 1...99999)); t.solid = old.solid; t.lattice = old.lattice;
        t.clipLow = old.clipLow; t.clipHigh = old.clipHigh
    }
    func combine(_ t: inout Terrain) {
        guard let p = picture?.resized(t.n) else { return };
        for i in t.h.indices {
            let a = t.h[i], b = p.h[i], r: Float = [b, a + b, a - b, a * b, max(a, b), min(a, b), abs(a - b)][blend];
            t.h[i] = max(0, min(1, a + (r - a) * mix))
        }
    }
    func export(heights: Bool) {
        if heights {
            guard let u = Panels.save("Heights", "png") else { return };
            do { try Formats.writeHeights(t, u) } catch { self.error = error.localizedDescription }
        } else {
            Files.exportMesh(t.mesh(grid: min(t.n, 513), error: 0.0015)) { error = $0 }
        }
    }
}
/// The heights as a picture, drawn again only when they change.
private struct HeightImage: View, Equatable {
    let t: Terrain, color: Bool
    var body: some View {
        if let i = Self.image(t, color) { Image(decorative: i, scale: 1).resizable() }
    }
    static func image(_ t: Terrain, _ color: Bool) -> CGImage? {
        let n = min(t.n, 512), k = Float(t.n - 1) / Float(max(1, n - 1));
        var b = [UInt8](repeating: 255, count: n * n * 4);
        let stops = [
            V3(0.1, 0.18, 0.42), V3(0.16, 0.5, 0.55), V3(0.3, 0.6, 0.28), V3(0.78, 0.7, 0.35), V3(0.6, 0.38, 0.25),
            V3(1, 1, 1),
        ]
        for y in 0..<n {
            for x in 0..<n {
                let h = max(0, min(1, t.h[Int(Float(n - 1 - y) * k) * t.n + Int(Float(x) * k)])); var c = V3(h, h, h);
                if color {
                    let q = h * 5, i = min(4, Int(q)); c = simd_mix(stops[i], stops[i + 1], V3(repeating: q - Float(i)))
                }; if h < t.clipLow || h > t.clipHigh { c *= 0.25 }; let o = (y * n + x) * 4;
                for j in 0..<3 { b[o + j] = UInt8(c[j] * 255) }
            }
        }
        return CGDataProvider(data: Data(b) as CFData).flatMap {
            CGImage(
                width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil,
                shouldInterpolate: true, intent: .defaultIntent)
        }
    }
}
struct HeightCanvas: View {
    let t: Terrain, color: Bool, paint: (SIMD2<Float>) -> Void, end: () -> Void
    var body: some View {
        GeometryReader { g in
            HeightImage(t: t, color: color).equatable().gesture(
                DragGesture(minimumDistance: 0).onChanged { d in
                    let p = SIMD2(Float(d.location.x / g.size.width), Float(1 - d.location.y / g.size.height));
                    paint(simd_clamp(p, .zero, .one))
                }.onEnded { _ in end() })
        }.clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .accessibilityElement().accessibilityLabel("Height map. Drag to paint.")
    }
}

// MARK: mesh, pictures, replicate, randomize
struct MeshEditor: View {
    @ObservedObject var model: Model; let o: Object, key: UUID, m: Mesh
    @State private var eps: Float = 0.001; @State private var turn: Float = 30
    func act(_ name: String, _ f: (inout Mesh) -> Void) {
        var n = m; f(&n); n.computeNormals(); model.edit(name) { $0.meshes[key] = n }
    }
    var preview: Scene {
        var s = Scene(), q = Object(.mesh, "m", Xform(rot: V3(0, turn, 0), scale: o.xf.scale)); s.meshes[key] = m;
        q.mesh = key; q.material = o.material; s.objects = [q]; return Stage.object(s)
    }
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: Space.l) {
                LivePreview(scene: preview); Num("Turn", $turn, -180...180).controlSize(.small)
            }.padding(Space.l)
            Divider()
            Fields(.editor) {
                Section {
                    LabeledContent("Points", value: m.positions.count.formatted())
                    LabeledContent("Triangles", value: (m.triangles.count / 3).formatted())
                    Toggle(
                        "Smooth shading",
                        isOn: Binding {
                            m.smooth
                        } set: { on in
                            act("Smooth Shading") { $0.smooth = on }
                        })
                }
                Section("Shape") {
                    HStack(spacing: Space.s) {
                        Button("Subdivide") { act("Subdivide") { $0.subdivide() } }.disabled(tooBig)
                            .help("Four triangles in place of each one")
                        Button("Relax") { act("Relax") { $0.relax() } }.help("Evens out the bumps")
                        Button("Reverse Faces") {
                            act("Reverse Faces") {
                                for i in stride(from: 0, to: $0.triangles.count, by: 3) {
                                    $0.triangles.swapAt(i, i + 1)
                                }
                            }
                        }.help("Turns the outside in")
                    }
                }
                Section("Join") {
                    Num("Distance", $eps, 0.0001...0.1, digits: 4)
                    Button("Join Near Points") { act("Join Points") { $0.weld(eps) } }
                }
            }.frame(width: Size.panel)
        }
    }
    private var tooBig: Bool { m.triangles.count > 6_000_000 }
}
struct PictureLibrary: View {
    @ObservedObject var model: Model
    var body: some View {
        if model.scene.pictures.isEmpty {
            ContentUnavailableView {
                Label("No Pictures", systemImage: "photo")
            } description: {
                Text("Pictures you add can be used in textures, lights and picture objects.")
            } actions: {
                Button("Add Pictures…", action: add)
            }
        } else {
            ScrollView {
                LazyVGrid(columns: Tile.columns(128), spacing: Space.xl) {
                    ForEach(model.scene.pictures) { p in
                        VStack(spacing: Space.s) {
                            if let i = decodeImage(p.png) {
                                Image(decorative: i, scale: 1).resizable().aspectRatio(contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                                    .frame(height: 96)
                            }
                            Text(p.name).font(.small).lineLimit(1).truncationMode(.middle)
                            HStack(spacing: Space.s) {
                                Button("Place") { model.createPicture(p) }
                                Button("Delete", role: .destructive) { delete(p) }
                            }.controlSize(.small)
                        }
                    }
                }.padding(Space.l)
            }.safeAreaInset(edge: .bottom) {
                HStack {
                    Button("Add Pictures…", action: add); Spacer()
                }.padding(Space.l).background(.bar)
            }
        }
    }
    private func add() {
        let p = Panels.open(Files.pictures, many: true).compactMap(Files.picture);
        model.edit("Add Pictures") { $0.pictures += p }
    }
    private func delete(_ p: Picture) { model.edit("Delete Picture") { $0.pictures.removeAll { $0.id == p.id } } }
}
struct ReplicateSheet: View {
    @ObservedObject var model: Model; @State private var n = 5;
    @State private var x = Xform(pos: V3(25, 0, 0), scale: V3(1, 1, 1))
    var body: some View {
        SheetFrame(
            title: "Replicate", confirm: "Replicate", cancel: { model.sheet = nil },
            done: {
                model.duplicate(x, times: n); model.sheet = nil
            }
        ) {
            Fields(.sheet) {
                Section {
                    Count("Copies", $n, 1...1000)
                }
                Section {
                    Vec("Move", $x.pos); Vec("Rotate", $x.rot); Vec("Scale", $x.scale)
                } header: {
                    Text("Each Step")
                } footer: {
                    Text("Every copy adds one more step.")
                }
            }.scrollDisabled(true)
        }
    }
}
struct RandomizeSheet: View {
    @ObservedObject var model: Model; @State private var p = V3(20, 0, 20); @State private var r = V3(0, 180, 0);
    @State private var s: Float = 0.2
    var body: some View {
        SheetFrame(
            title: "Randomize", confirm: "Randomize", cancel: { model.sheet = nil },
            done: {
                model.randomize(pos: p, rot: r, size: s); model.sheet = nil
            }
        ) {
            Fields(.sheet) {
                Section {
                    Vec("Spread", $p); Vec("Rotate", $r); Num("Size change", $s)
                }
            }.scrollDisabled(true)
        }
    }
}

// MARK: motion
struct MotionEditor: View {
    @ObservedObject var model: Model; @State private var track: UUID?;
    @State private var boards: [(Double, CGImage)] = []; @State private var frames = 12; @State private var drawing = 0
    var length: Double { max(0.01, model.scene.timeline.duration) }
    func name(_ t: Track) -> String {
        "\(t.object.flatMap { model.scene[$0]?.name } ?? "Scene") · \(t.keys.kind.rawValue)"
    }
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TransportBar(model: model, shortcut: false); Divider()
                tracks.frame(minHeight: 144, maxHeight: .infinity); Divider()
                storyboard.frame(height: 256)
            }
            Divider()
            VStack(spacing: 0) {
                LivePreview(
                    scene: {
                        var s = model.shown; s.timeline = Timeline(); return s
                    }(), samples: model.playing ? 1 : 8
                ).aspectRatio(
                    CGFloat(model.scene.render.width) / CGFloat(max(1, model.scene.render.height)), contentMode: .fit
                ).padding([.top, .horizontal], Space.l)
                settings
            }.frame(width: Size.panel)
        }
    }
    private var tracks: some View {
        List(selection: $track) {
            ForEach(model.scene.timeline.tracks) { t in
                HStack(spacing: Space.s) {
                    Text(name(t)).lineLimit(1).frame(width: 192, alignment: .leading)
                    keys(of: t).frame(height: Size.control)
                }.tag(t.id)
            }
        }.onDeleteCommand { if let t = track { delete(t) } }
            .overlay {
                if model.scene.timeline.tracks.isEmpty {
                    ContentUnavailableView(
                        "No Keys Yet", systemImage: "diamond",
                        description: Text("Move the time, change something, then add a key."))
                }
            }
    }
    private func keys(of t: Track) -> some View {
        GeometryReader { g in
            ZStack {
                Capsule().fill(.quaternary).frame(height: 2)
                Rectangle().fill(Color.accentColor).frame(width: 1).position(
                    x: model.time / length * g.size.width, y: g.size.height / 2)
                ForEach(t.keys.times.indices, id: \.self) { k in
                    let time = t.keys.times[k]
                    KeyMark(name: name(t), time: time, length: length, stops: stops(for: time), magnet: model.magnet) {
                        let fps = Double(max(1, model.scene.timeline.fps)), to = ($0 * fps).rounded() / fps
                        change(t.id, "Move Key") { $0.keys.move(k, to: max(0, min(length, to))) }
                    } delete: {
                        if t.keys.times.count > 1 {
                            change(t.id, "Delete Key") { $0.keys.remove(k) }
                        } else {
                            delete(t.id)
                        }
                    } go: {
                        model.setTime(time)
                    }
                }
            }
        }
    }
    /// Where a dragged key holds: the start, the end, the current time and the keys of every track.
    private func stops(for time: Double) -> [Double] {
        [0, length, model.time] + model.scene.timeline.tracks.flatMap(\.keys.times).filter { $0 != time }
    }
    private func change(_ id: UUID, _ name: String, live: Bool = false, _ f: (inout Track) -> Void) {
        model.edit(name, live: live) { s in
            if let i = s.timeline.tracks.firstIndex(where: { $0.id == id }) { f(&s.timeline.tracks[i]) }
        }
    }
    private func delete(_ id: UUID) { model.edit("Delete Track") { $0.timeline.tracks.removeAll { $0.id == id } } }
    private var storyboard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                Text("Storyboard").font(.heading); Spacer()
                Count("Frames", $frames, 4...60, step: 4).fixedSize()
                Button("Refresh", systemImage: "arrow.clockwise") { drawing += 1 }.labelStyle(.iconOnly)
                    .help("Draw the storyboard again")
            }.controlSize(.small)
            ScrollView {
                LazyVGrid(columns: Tile.columns(104), spacing: Space.l) {
                    ForEach(boards.indices, id: \.self) { i in
                        Button {
                            model.setTime(boards[i].0)
                        } label: {
                            VStack(spacing: Space.xs) {
                                Image(decorative: boards[i].1, scale: 1).resizable().aspectRatio(contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                                Text(String(format: "%.2f s", boards[i].0)).font(.small).monospacedDigit()
                            }
                        }.buttonStyle(.plain).help("Go to this time")
                    }
                }
            }
        }.padding([.top, .horizontal], Space.l).task(id: "\(frames) \(drawing)") { await draw() }
    }
    private var settings: some View {
        Fields(.editor) {
            if let t = model.scene.timeline.tracks.first(where: { $0.id == track }) {
                Section(name(t)) {
                    CurveEditor(
                        c: Binding {
                            model.scene.timeline.tracks.first { $0.id == t.id }?.curve ?? t.curve
                        } set: { v in
                            change(t.id, "Time Curve", live: true) { $0.curve = v }
                        }, label: "Time curve"
                    ).frame(height: 144).padding(.vertical, Space.xs)
                    HStack(spacing: Space.s) {
                        Menu("Time Curve") {
                            ForEach(timeCurves, id: \.0) { c in
                                Button(c.0) { change(t.id, "Time Curve") { $0.curve = c.1 } }
                            }
                        }.asButtons()
                        Button("More Points") {
                            change(t.id, "Time Curve") {
                                let c = $0.curve, n = min(33, c.count * 2 - 1);
                                $0.curve = (0..<n).map { curveValue(c, Float($0) / Float(n - 1)) }
                            }
                        }
                    }
                    Row("Speed") {
                        HStack(spacing: Space.s) {
                            Button("Half") { change(t.id, "Scale Time") { $0.keys.scale(2) } }
                            Button("Double") { change(t.id, "Scale Time") { $0.keys.scale(0.5) } }
                        }
                    }
                    Button("Delete Track", role: .destructive) { delete(t.id) }
                }
            } else {
                Section { Text("Select a track to shape its timing.").foregroundStyle(.secondary) }
            }
            Section {
                Menu("Add Key") {
                    key(.camera, nil); key(.sky, nil)
                    if let o = model.primary {
                        Section(o.name) {
                            key(.transform, o.id); key(.material, o.id)
                            if o.kind == .light { key(.light, o.id) }
                            if o.kind == .terrain { key(.terrain, o.id) }
                        }
                    }
                }.asButtons()
                Picker("Frames per second", selection: model.bind(\.timeline.fps, "Frame Rate")) {
                    ForEach([10, 12, 15, 24, 25, 30, 50, 60], id: \.self) { Text("\($0)").tag($0) }
                }
            }
        }
    }
    private func key(_ k: TrackKind, _ o: UUID?) -> some View {
        Button(k.rawValue.capitalized) {
            let t = model.time; model.edit("Add Key") { $0.key(k, o, at: t) }
        }
    }
    /// Draws the storyboard, and starts over when the number of frames changes.
    func draw() async {
        let s = model.scene, n = frames, h = max(24, 200 * s.render.height / max(1, s.render.width)); boards = [];
        for i in 0..<n {
            let t = s.timeline.duration * Double(i) / Double(max(1, n - 1)),
                r = await Task.detached {
                    try? Renderer.shared.get().image(s.at(t), width: 200, height: min(400, h), samples: 3, time: t)
                }.value
            ; if Task.isCancelled { return }; if let r { boards.append((t, r)) }
        }
    }
}
struct KeyMark: View {
    let name: String, time: Double, length: Double, stops: [Double], magnet: Bool
    let move: (Double) -> Void, delete: () -> Void, go: () -> Void
    @State private var dragged: Double?
    @State private var hold = TimeMagnet()
    var body: some View {
        GeometryReader { g in
            let scale = g.size.width / max(0.01, length)
            Rectangle().fill(hold.holds ? Color.guide : .keyframe).frame(width: Size.mark, height: Size.mark)
                .rotationEffect(.degrees(45)).frame(width: Size.control, height: Size.control)
                .contentShape(Rectangle()).position(
                    x: (dragged ?? time) * scale, y: g.size.height / 2
                )
                .gesture(
                    DragGesture(minimumDistance: 2).onChanged {
                        dragged = hold.time(
                            at: time * scale + $0.translation.width, g.size.width, length, stops, on: magnet)
                    }.onEnded { _ in
                        if let dragged { move(dragged) }
                        dragged = nil
                        hold = TimeMagnet()
                    }
                ).onTapGesture(perform: go).contextMenu { Button("Delete Key", role: .destructive, action: delete) }
                .accessibilityElement().accessibilityLabel("\(name) key at \(String(format: "%.2f", time)) seconds")
                .accessibilityAddTraits(.isButton).accessibilityAction(.default, go)
                .accessibilityAction(named: "Delete", delete)
        }
    }
}
