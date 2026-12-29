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
        HStack {
            SunDial(az: m.bind(\.sky.v.azimuth, "Sun Direction"), alt: m.bind(\.sky.v.altitude, "Sun Direction")).frame(
                width: 84, height: 84);
            VStack(alignment: .leading) {
                Toggle("Sunlight", isOn: m.bind(\.sky.sunOn, "Sunlight"));
                Toggle("Turns with camera", isOn: m.bind(\.sky.linkSun, "Link Sun"));
                Tint("Sun", m.bind(\.sky.v.sunColor, "Sun Colour"))
            }
        }
        f(m, "Direction", \.sky.v.azimuth, -180...180); f(m, "Height", \.sky.v.altitude, -90...90);
        f(m, "Disc size", \.sky.v.sunDisc, 0...6); f(m, "Glow", \.sky.v.sunGlow, 0...2);
        Tint("Glow colour", m.bind(\.sky.v.haloColor, "Glow Colour")); f(m, "Shadow strength", \.sky.v.shadows);
        Tint("Ambient light", m.bind(\.sky.v.ambient, "Ambient"))
    }
    @ViewBuilder static func night(_ m: Model) -> some View {
        f(m, "Moon phase", \.sky.v.moonPhase); f(m, "Moon size", \.sky.v.moonSize, 0.2...8);
        f(m, "Edge softness", \.sky.v.moonSoftness); f(m, "Earthshine", \.sky.v.earthshine);
        f(m, "Stars", \.sky.v.stars, 0...2); f(m, "Comets", \.sky.v.comets);
        f(m, "Horizon illusion", \.sky.v.horizonIllusion); f(m, "Ring", \.sky.v.ring);
        f(m, "Ring radius", \.sky.v.ringRadius, 0.05...1);
        Toggle("Second ring", isOn: m.bind(\.sky.secondaryRing, "Second Ring")); f(m, "Rainbow", \.sky.v.rainbow);
        f(m, "Rainbow radius", \.sky.v.rainbowRadius, 0.2...1.4)
    }
    @ViewBuilder static func air(_ m: Model) -> some View {
        Choice("Mode", m.bind(\.sky.mode, "Sky Mode"), skyModes); Tint("Sky", m.bind(\.sky.v.skyColor, "Sky Colour"));
        Tint("Horizon", m.bind(\.sky.v.horizonColor, "Horizon Colour")); Divider(); f(m, "Haze", \.sky.v.hazeAmount);
        f(m, "Haze height", \.sky.v.hazeHeight, 0...100); f(m, "Sun tints haze", \.sky.v.hazeBlend);
        Tint("Haze colour", m.bind(\.sky.v.hazeColor, "Haze Colour"));
        Vec("Colour fade", m.bind(\.sky.v.colorPerspective, "Colour Perspective")); Divider();
        f(m, "Fog", \.sky.v.fogAmount); f(m, "Fog height", \.sky.v.fogHeight, 0...100);
        f(m, "Sun tints fog", \.sky.v.fogBlend); f(m, "Fog patches", \.sky.v.fogTurbulence);
        Tint("Fog colour", m.bind(\.sky.v.fogColor, "Fog Colour")); Divider();
        Toggle("Volumetric air (slow)", isOn: m.bind(\.sky.volumetricWorld, "Volumetric World"));
        if m.shown.sky.volumetricWorld { f(m, "Air density", \.sky.v.volumetric) }
    }
    @ViewBuilder static func clouds(_ m: Model) -> some View {
        Toggle("Stratus (high, streaked)", isOn: m.bind(\.sky.stratus, "Stratus"));
        Tint("Stratus colour", m.bind(\.sky.v.stratusColor, "Stratus Colour"));
        Toggle("Cumulus (low, puffy)", isOn: m.bind(\.sky.cumulus, "Cumulus"));
        Tint("Cumulus colour", m.bind(\.sky.v.cumulusColor, "Cumulus Colour")); f(m, "Cover", \.sky.v.cloudCover);
        f(m, "Height", \.sky.v.cloudHeight, 40...1500); f(m, "Frequency", \.sky.v.cloudFrequency, 0.05...6);
        f(m, "Contrast", \.sky.v.cloudAmplitude); f(m, "Turbulence", \.sky.v.cloudTurbulence);
        f(m, "Wind speed", \.sky.v.windSpeed, 0...50); f(m, "Shape over time", \.sky.v.cloudMorph, 0...20);
        Toggle("Clouds move with camera", isOn: m.bind(\.sky.linkClouds, "Link Clouds"))
        gel("Cumulus texture", m, \.sky.cumulusTexture); gel("Stratus texture", m, \.sky.stratusTexture)
    }
    static func gel(_ t: String, _ m: Model, _ k: WritableKeyPath<Scene, Texture?>) -> some View {
        Row(t) {
            HStack {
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
struct SkyLab: View {
    @ObservedObject var model: Model; @State private var tab = "Sun and Moon"
    var preview: Scene { var s = model.shown; s.timeline = Timeline(); return s }
    var body: some View {
        SheetFrame(title: "Sky Lab", width: 940, height: 680, done: { model.lab = nil }) {
            HStack(spacing: 0) {
                VStack(alignment: .leading) {
                    LivePreview(scene: preview).aspectRatio(
                        CGFloat(model.scene.render.width) / CGFloat(max(1, model.scene.render.height)),
                        contentMode: .fit);
                    HStack {
                        TextField("Name", text: model.bind(\.sky.name, "Sky Name")).textFieldStyle(.roundedBorder);
                        Button("Add to Library") { Libraries.skies.add(model.shown.sky.name, model.shown.sky) };
                        Button("Randomize") { model.edit("Randomize Sky") { SkyTools.randomize(&$0.sky) } };
                        Button("Undo") { model.undo?.undo() }
                    }; Divider().padding(.vertical, 4); ScrollView { SkyGrid(model: model).padding(3) }
                }.padding()
                VStack {
                    Picker("Section", selection: $tab) {
                        ForEach(["Sun and Moon", "Clouds", "Atmosphere"], id: \.self) { Text($0) }
                    }.pickerStyle(.segmented).labelsHidden();
                    ScrollView {
                        VStack(alignment: .leading, spacing: 7) {
                            switch tab {
                            case "Clouds": SkyTools.clouds(model);
                            case "Atmosphere": SkyTools.air(model);
                            default: SkyTools.sun(model); Divider(); SkyTools.night(model)
                            }
                        }.padding(.trailing, 10)
                    }
                }.frame(width: 340).padding()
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
            Thumb("t" + Thumbs.key(texture), 44) { [t = texture, p = model.scene.pictures] in Stage.texture(t, p) }
        }.buttonStyle(.plain).help("Edit \(texture.name)").accessibilityLabel("Edit texture \(texture.name)").sheet(
            isPresented: $editing
        ) { TextureLab(model: model, texture: $texture) }
    }
}
struct MaterialLab: View {
    @ObservedObject var model: Model; @State private var m: Material; @State private var shape = Kind.sphere
    init(model: Model) { self.model = model; _m = State(initialValue: model.primary?.material ?? Material()) }
    static let names = ["A", "B", "C", "D"]
    var textured: [Int] { m.slots.indices.filter { m.slots[$0] != nil } }
    var body: some View {
        SheetFrame(
            title: "Materials Lab", width: 1000, height: 700, cancel: { model.lab = nil },
            done: {
                model.setMaterial(m); model.lab = nil
            }
        ) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    LivePreview(scene: Stage.material(m, model.scene.pictures, kind: shape), samples: 24).aspectRatio(
                        1, contentMode: .fit);
                    Picker("Preview on", selection: $shape) {
                        ForEach([Kind.sphere, .cube, .cylinder, .plane]) { Text($0.rawValue.capitalized).tag($0) }
                    }; TextField("Name", text: $m.name).textFieldStyle(.roundedBorder)
                    Picker("Kind", selection: $m.volume) {
                        Text("Surface").tag(false); Text("Volume").tag(true)
                    }.pickerStyle(.segmented); Choice("Shading", $m.mode, m.volume ? volumeModes : surfaceModes)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("Receive shadows", isOn: $m.receiveShadows);
                            Toggle("Cast shadows", isOn: $m.castShadows); Toggle("Self shadows", isOn: $m.selfShadows);
                            Toggle("Additive", isOn: $m.additive); Toggle("Blur with distance", isOn: $m.distanceBlur);
                            Toggle("Blend with altitude", isOn: $m.blendAltitude);
                            Toggle("Blend with distance", isOn: $m.blendDistance);
                            if m.volume { Num("Edge", $m.v.edge); Num("Quality", $m.v.quality) };
                            Num("Fuzzy factor", $m.v.fuzzy, 0...4)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.frame(width: 290).padding()
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 8) {
                            ForEach(textured, id: \.self) { slot($0) };
                            if let i = m.slots.firstIndex(where: { $0 == nil }) {
                                Button("Add Texture", systemImage: "plus") {
                                    m.slots[i] = TexSlot(Presets.textures[0].items[0])
                                }.frame(maxWidth: .infinity, alignment: textured.isEmpty ? .leading : .center)
                            }
                        }
                        Text(
                            textured.isEmpty
                                ? "Add a texture to let it drive the channels below."
                                : "Each channel uses its value or colour unless a texture is chosen. Choose A and B to mix them by altitude, or A, B and C to mix A and B by the alpha of C."
                        ).font(.caption).foregroundStyle(.secondary)
                        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                            GridRow {
                                Text("Channel"); Text("Value or colour");
                                ForEach(textured, id: \.self) { Text(Self.names[$0]) }
                            }.foregroundStyle(.secondary);
                            Text("Colour").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary);
                            ForEach(Channel.allCases.filter(\.isColor)) { row($0) };
                            Text("Value").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary);
                            ForEach(Channel.allCases.filter { !$0.isColor && (m.volume || $0 != .density) }) { row($0) }
                        }
                        HStack {
                            Button("Randomize Textures") {
                                var r = SplitMix(.random(in: 0...(.max)));
                                for i in 0..<2 { m.slots[i] = TexSlot(.random(&r)) };
                                m.sources[Channel.diffuseColor.rawValue] = 1;
                                m.sources[Channel.ambientColor.rawValue] = 1; m.sources[Channel.bump.rawValue] = 2;
                                m.v.bump = .random(in: 0...1)
                            }; Button("Add to Library") { Libraries.materials.add(m.name, m) };
                            Button("Reset") { m = Material() }
                        }
                    }.padding()
                }
            }
        }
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
                ).frame(width: 300)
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
                VStack(spacing: 4) {
                    TextureButton(
                        model: model,
                        texture: Binding {
                            m.slots[i]?.texture ?? q.texture
                        } set: {
                            m.slots[i]?.texture = $0
                        });
                    Text(q.texture.name).font(.caption).lineLimit(1)
                    Picker("Mapping", selection: s(i, \.mapping, 0)) {
                        ForEach(mappingModes.indices, id: \.self) { Text(mappingModes[$0]).tag($0) }
                    }.labelsHidden().accessibilityLabel("Mapping");
                    small(
                        "Scale",
                        Binding {
                            m.slots[i]?.xf.scale ?? V3(1, 1, 1)
                        } set: {
                            m.slots[i]?.xf.scale = $0
                        });
                    small("Turn", s(i, \.xf.rot, V3())); small("Move", s(i, \.xf.pos, V3()))
                    Menu("Options") {
                        Toggle("Symmetric tiling", isOn: s(i, \.symmetric, false));
                        Toggle("Decal", isOn: s(i, \.decal, false)); Toggle("Centred", isOn: s(i, \.centered, false));
                        Toggle("Alpha scale", isOn: s(i, \.alphaScale, false)); Divider();
                        Button("Remove Texture") { m.slots[i] = nil }
                    }
                }
            }
        }.frame(maxWidth: .infinity)
    }
    func small(_ t: String, _ b: Binding<V3>) -> some View {
        HStack(spacing: 2) {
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
    init(model: Model, texture: Binding<Texture>) {
        self.model = model; _texture = texture; _t = State(initialValue: texture.wrappedValue)
    }
    var body: some View {
        SheetFrame(
            title: "Deep Texture Editor", width: 1040, height: 700, cancel: { dismiss() },
            done: {
                texture = t; dismiss()
            }
        ) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading) {
                    LivePreview(scene: Stage.texture(t, model.scene.pictures), samples: 4).aspectRatio(
                        1, contentMode: .fit);
                    TextField("Name", text: $t.name).textFieldStyle(.roundedBorder);
                    HStack {
                        Button("Randomize") {
                            var r = SplitMix(.random(in: 0...(.max))); t = .random(&r)
                        }; Button("Add to Library") { mine.add(t.name, t) }
                    }
                    Picker("Picture", selection: $t.picture) {
                        Text("None").tag(UUID?.none);
                        ForEach(model.scene.pictures) { Text($0.name).tag(UUID?.some($0.id)) }
                    }.help("Use a picture in place of the first component");
                    Toggle("Invert alpha", isOn: $t.invertAlpha)
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 46))]) {
                            ForEach(mine.items) { i in
                                pick(i.value).contextMenu { Button("Delete", role: .destructive) { mine.delete(i.id) } }
                            }; ForEach(Presets.textures) { g in ForEach(g.items) { pick($0) } }
                        }
                    }
                }.frame(width: 250).padding()
                Divider();
                ScrollView {
                    VStack {
                        HStack(alignment: .top, spacing: 8) { ForEach(t.components.indices, id: \.self) { comp($0) } }
                        HStack {
                            if t.components.count > 1 { Choice("Mix 1 and 2", $t.blend1, blendNames) };
                            if t.components.count > 2 { Choice("Mix with 3", $t.blend2, blendNames) }; Spacer();
                            if t.components.count < 3 {
                                Button("Add Component") {
                                    t.components.append(
                                        TexComponent(
                                            Noise(.gradient, 6, octaves: 4),
                                            [V3(0, 0, 0), V3(0.5, 0.5, 0.5), V3(1, 1, 1)]))
                                }
                            }
                        }
                    }.padding()
                }
            }
        }
    }
    func pick(_ x: Texture) -> some View {
        Button {
            t = x
        } label: {
            Thumb("t" + Thumbs.key(x), 44) { [p = model.scene.pictures] in Stage.texture(x, p) }
        }.buttonStyle(.plain).help(x.name).accessibilityLabel(x.name)
    }
    func b<T>(_ i: Int, _ k: WritableKeyPath<TexComponent, T>) -> Binding<T> {
        Binding {
            t.components.indices.contains(i) ? t.components[i][keyPath: k] : TexComponent()[keyPath: k]
        } set: {
            if t.components.indices.contains(i) { t.components[i][keyPath: k] = $0 }
        }
    }
    func comp(_ i: Int) -> some View {
        let c = t.components[i];
        return GroupBox("Component \(i + 1)") {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Thumb("c" + Thumbs.key(c), 90) { Stage.texture(Texture("c", [c])) };
                    VStack(alignment: .leading) {
                        Toggle("Colour", isOn: b(i, \.outColor)); Toggle("Alpha", isOn: b(i, \.outAlpha));
                        Toggle("Bump", isOn: b(i, \.outBump));
                        if t.components.count > 1 { Button("Remove") { t.components.remove(at: i) } }
                    }
                }
                noise("Noise", b(i, \.noise)); Divider();
                Text("Phase").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary);
                Num("Amount", b(i, \.phaseAmount), 0...2); if c.phaseAmount > 0 { noise("Phase noise", b(i, \.phase)) };
                Divider(); Choice("Filter", b(i, \.filter), filterNames);
                if c.filter > 0 {
                    Num("A", b(i, \.a), -10...10); Num("B", b(i, \.b), -10...10); Num("C", b(i, \.c), -10...10)
                }; Num("Bump height", b(i, \.bump), -4...4); Divider();
                Choice("Colours", b(i, \.colorMode), colorModes);
                HStack {
                    ForEach(0..<min(3, c.colors.count), id: \.self) { k in
                        Tint("", b(i, \.colors[k])).labelsHidden().accessibilityLabel("Colour \(k + 1)")
                    }
                }
            }
        }.frame(minWidth: 230, maxWidth: .infinity)
    }
    @ViewBuilder func noise(_ n: String, _ v: Binding<Noise>) -> some View {
        Picker(n, selection: v.type) { ForEach(NoiseType.allCases) { Text($0.label).tag($0) } };
        Choice("Mode", v.mode, noiseModes); Stepper("Octaves: \(v.wrappedValue.octaves)", value: v.octaves, in: 1...10);
        Picker("Dimensions", selection: v.dims) { ForEach(1..<4) { Text("\($0)D").tag($0) } }.pickerStyle(.segmented);
        Vec("Frequency", v.freq); Vec("Angle", v.angle)
    }
}

// MARK: terrain
struct TerrainLab: View {
    @ObservedObject var model: Model; let id: UUID?, original: Terrain; @State private var t: Terrain;
    @State private var past: [Terrain] = []; @Kept("brush.amount") private var amount: Float = 0.5;
    @Kept("brush.radius") private var radius: Float = 0.08; @Kept("brush.soft") private var soft: Float = 0.6;
    @Kept("brush.flow") private var flow: Float = 0.25; @Kept("brush.level") private var level: Float = 0.6;
    @AppStorage("brush.mode") private var mode = Terrain.PaintMode.raise;
    @State private var curve: [Float] = [0, 0.25, 0.5, 0.75, 1]; @State private var colour = true;
    @State private var stroke = false; @State private var picture: Terrain?; @State private var mix: Float = 0.5;
    @State private var blend = 0; @State private var error: String?
    init(model: Model) {
        self.model = model; let o = model.primary; id = o?.id; let q = o?.terrain ?? .make(.hills, n: 256, seed: 1);
        original = q; _t = State(initialValue: q)
    }
    func act(_ f: (inout Terrain) -> Void) { past.append(t); if past.count > 40 { past.removeFirst() }; f(&t) }
    var preview: Scene {
        var s = Scene(); var o = Object(.terrain, "t", model.primary?.xf ?? Xform(scale: V3(120, 36, 120)));
        o.xf.pos = .zero; o.xf.rot = V3(0, 0, 0); o.terrain = t.n > 512 ? t.resized(512) : t;
        o.material = model.primary?.material ?? Material(); s.objects = [o]; s.sky.v.hazeAmount = 0;
        s.sky.v.azimuth = 230; s.camera.v.fov = 34; let r = length(o.xf.scale);
        s.camera.v.pos = V3(0.35, 0.5, -0.95) * r * 0.98; s.camera.look(at: V3(0, -0.02 * r, 0)); return s
    }
    var body: some View {
        SheetFrame(
            title: "Terrain Editor", width: 1140, height: 760, cancel: { model.lab = nil },
            done: {
                let v = t; model.edit("Edit Terrain") { s in if let id { s[id]?.terrain = v } }; model.lab = nil
            }
        ) {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Section2("New Land") {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 10)], spacing: 12) {
                                ForEach(LandForm.allCases) { f in
                                    Button {
                                        act { make(f, &$0) }
                                    } label: {
                                        Tile(f.rawValue, "land" + f.rawValue, 62) { Stage.land(f) }
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                        Num("Strength", $amount).padding(.top, 12)
                            .help("How much the effects below change the land")
                        ForEach(TerrainTool.sections, id: \.0) { n, l in
                            Section2(n, open: n == "Generate" || n == "Shape") {
                                LazyVGrid(
                                    columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible())], spacing: 2
                                ) {
                                    ForEach(l) { k in
                                        EffectButton(tool: k) {
                                            act { $0.apply(k, amount: amount, seed: .random(in: 1...99999)) }
                                        }
                                    }
                                }
                            }
                        }
                    }.padding(.horizontal, Size.margin).padding(.bottom, Size.margin)
                }.frame(width: 320); Divider()
                VStack(spacing: 8) {
                    HeightCanvas(t: $t, colour: colour) { p, began in
                        if began { past.append(t); if past.count > 40 { past.removeFirst() } };
                        t.paint(
                            at: p, radius: radius, softness: soft, flow: flow, level: level, mode: mode,
                            original: original.n == t.n ? original.h : nil)
                    }.aspectRatio(1, contentMode: .fit)
                    BrushPicker(mode: $mode).padding(.vertical, 4);
                    HStack {
                        Num("Brush size", $radius, 0.005...0.5); Num("Softness", $soft)
                    };
                    HStack {
                        Num("Flow", $flow); Num("Level", $level)
                    }
                }.padding(); Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        LivePreview(scene: preview, samples: 6).frame(height: 200);
                        HStack {
                            Button("Undo") { if let p = past.popLast() { t = p } }.disabled(past.isEmpty)
                                .keyboardShortcut("z");
                            Button("Restore") { act { $0 = original } }; Toggle("Altitude colours", isOn: $colour)
                        }
                        Picker(
                            "Resolution",
                            selection: Binding {
                                t.n
                            } set: { n in
                                act { $0 = $0.resized(n) }
                            }
                        ) {
                            ForEach(Array(Set([16, 32, 64, 128, 256, 512, 1024, 2048, t.n])).sorted(), id: \.self) {
                                Text("\($0) × \($0)").tag($0)
                            }
                        }; Num("Clip below", $t.clipLow); Num("Clip above", $t.clipHigh);
                        Toggle("Solid", isOn: $t.solid); Toggle("Mirrored lattice", isOn: $t.lattice)
                        Text("Height filter").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary);
                        CurveEditor(c: $curve, label: "Height filter").frame(height: 110);
                        HStack {
                            Button("Apply") {
                                act { $0.filter((0...256).map { curveValue(curve, Float($0) / 256) }, blend: amount) }
                            }; Button("Steps") { curve = [0, 0, 0.3, 0.3, 0.65, 0.65, 1, 1] };
                            Button("Straight") { curve = [0, 0.25, 0.5, 0.75, 1] }
                        }
                        Text("Picture").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary);
                        HStack {
                            Button("Load…") {
                                guard let u = Panels.open(Formats.heightIn).first else { return };
                                do { picture = try Formats.readHeights(u, size: t.n) } catch {
                                    self.error = error.localizedDescription
                                }
                            };
                            if picture != nil {
                                Choice(
                                    "", $blend,
                                    ["Mix", "Add", "Subtract", "Multiply", "Highest", "Lowest", "Difference"]
                                ).labelsHidden()
                            }
                        };
                        if picture != nil {
                            Num("Strength", $mix);
                            HStack {
                                Button("Combine") { act(combine) };
                                Button("Replace") { act { $0.h = picture!.resized($0.n).h } }
                            }
                        }
                        HStack {
                            Button("Export Heights…") { export(heights: true) };
                            Button("Export Mesh…") { export(heights: false) }
                        }; if let e = error { Text(e).foregroundStyle(.red) }
                    }.padding()
                }.frame(width: 320)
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
struct HeightCanvas: View {
    @Binding var t: Terrain; let colour: Bool; let paint: (SIMD2<Float>, Bool) -> Void; @State private var on = false
    static func image(_ t: Terrain, _ colour: Bool) -> CGImage? {
        let n = min(t.n, 512), k = Float(t.n - 1) / Float(max(1, n - 1));
        var b = [UInt8](repeating: 255, count: n * n * 4);
        let stops = [
            V3(0.1, 0.18, 0.42), V3(0.16, 0.5, 0.55), V3(0.3, 0.6, 0.28), V3(0.78, 0.7, 0.35), V3(0.6, 0.38, 0.25),
            V3(1, 1, 1),
        ]
        for y in 0..<n {
            for x in 0..<n {
                let h = max(0, min(1, t.h[Int(Float(n - 1 - y) * k) * t.n + Int(Float(x) * k)])); var c = V3(h, h, h);
                if colour {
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
    var body: some View {
        GeometryReader { g in
            if let i = Self.image(t, colour) {
                Image(decorative: i, scale: 1).resizable().gesture(
                    DragGesture(minimumDistance: 0).onChanged { d in
                        let p = SIMD2(Float(d.location.x / g.size.width), Float(1 - d.location.y / g.size.height));
                        paint(simd_clamp(p, .zero, .one), !on); on = true
                    }.onEnded { _ in on = false })
            }
        }.accessibilityLabel("Height map. Drag to paint.")
    }
}

// MARK: mesh, pictures, replicate, randomize, report
struct MeshLab: View {
    @ObservedObject var model: Model; @State private var m: Mesh; @State private var past: [Mesh] = [];
    @State private var eps: Float = 0.001; @State private var turn: Float = 30
    init(model: Model) {
        self.model = model; _m = State(initialValue: model.primary?.mesh.flatMap { model.scene.meshes[$0] } ?? Mesh())
    }
    func act(_ f: (inout Mesh) -> Void) { past.append(m); f(&m); m.computeNormals() }
    var preview: Scene {
        var s = Scene(),
            o = Object(.mesh, "m", Xform(rot: V3(0, turn, 0), scale: model.primary?.xf.scale ?? V3(20, 20, 20)))
        ; let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!; s.meshes[id] = m; o.mesh = id;
        o.material = model.primary?.material ?? Material(); s.objects = [o]; return Stage.object(s)
    }
    var body: some View {
        SheetFrame(
            title: "Mesh Editor", width: 820, height: 572, cancel: { model.lab = nil },
            done: {
                let v = m; model.edit("Edit Mesh") { s in if let k = model.primary?.mesh { s.meshes[k] = v } };
                model.lab = nil
            }
        ) {
            HStack(alignment: .top) {
                VStack {
                    LivePreview(scene: preview); Num("Turn", $turn, -180...180)
                }.padding()
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(m.positions.count) points, \(m.triangles.count / 3) triangles");
                    Num("Join distance", $eps, 0.0001...0.1, digits: 4);
                    Button("Join Near Points") { act { $0.weld(eps) } }; Button("Relax") { act { $0.relax() } };
                    Button("Subdivide") { act { $0.subdivide() } }.disabled(m.triangles.count > 6_000_000);
                    Button("Subdivide and Relax") {
                        act {
                            $0.subdivide(); $0.relax()
                        }
                    }.disabled(m.triangles.count > 6_000_000);
                    Button("Turn Faces Around") {
                        act {
                            for i in stride(from: 0, to: $0.triangles.count, by: 3) { $0.triangles.swapAt(i, i + 1) }
                        }
                    }; Toggle("Smooth shading", isOn: $m.smooth);
                    Button("Undo") { if let p = past.popLast() { m = p } }.disabled(past.isEmpty).keyboardShortcut("z");
                    Spacer()
                }.frame(width: 230).padding()
            }
        }
    }
}
struct PictureLab: View {
    @ObservedObject var model: Model
    var body: some View {
        SheetFrame(title: "Picture Library", width: 620, height: 460, done: { model.lab = nil }) {
            VStack(alignment: .leading) {
                Button("Add Pictures…") {
                    let p = Panels.open(Files.pictures, many: true).compactMap(Files.picture);
                    model.edit("Add Pictures") { $0.pictures += p }
                };
                if model.scene.pictures.isEmpty {
                    ContentUnavailableView(
                        "No Pictures", systemImage: "photo",
                        description: Text("Pictures you add can be used in textures, lights and picture objects.")
                    ).frame(maxWidth: .infinity)
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))]) {
                        ForEach(model.scene.pictures) { p in
                            VStack {
                                if let i = decodeImage(p.png) {
                                    Image(decorative: i, scale: 1).resizable().aspectRatio(contentMode: .fit).frame(
                                        height: 90)
                                }; Text(p.name).lineLimit(1);
                                HStack {
                                    Button("Place") {
                                        model.lab = nil; model.createPicture(p)
                                    };
                                    Button("Delete", role: .destructive) {
                                        model.edit("Delete Picture") { $0.pictures.removeAll { $0.id == p.id } }
                                    }
                                }
                            }
                        }
                    }
                }
            }.padding()
        }
    }
}
struct StepForm: View {
    @Binding var x: Xform; var body: some View { Vec("Move", $x.pos); Vec("Rotate", $x.rot); Vec("Size ×", $x.scale) }
}
struct ReplicateSheet: View {
    @ObservedObject var model: Model; @State private var n = 5;
    @State private var x = Xform(pos: V3(25, 0, 0), scale: V3(1, 1, 1))
    var body: some View {
        SheetFrame(
            title: "Replicate", width: 400, height: 292, cancel: { model.lab = nil },
            done: {
                model.duplicate(x, times: max(1, min(1000, n))); model.lab = nil
            }
        ) {
            VStack(alignment: .leading) {
                Row("Copies") {
                    TextField("Copies", value: $n, format: .number).frame(width: 70).textFieldStyle(.roundedBorder)
                }; StepForm(x: $x); Text("Each copy adds one more step.").font(.caption).foregroundStyle(.secondary)
            }.padding()
        }
    }
}
struct RandomizeSheet: View {
    @ObservedObject var model: Model; @State private var p = V3(20, 0, 20); @State private var r = V3(0, 180, 0);
    @State private var s: Float = 0.2
    var body: some View {
        SheetFrame(
            title: "Randomize", width: 400, height: 240, cancel: { model.lab = nil },
            done: {
                model.randomize(pos: p, rot: r, size: s); model.lab = nil
            }
        ) {
            VStack(alignment: .leading) {
                Vec("Spread", $p); Vec("Rotate", $r); Num("Size change", $s)
            }.padding()
        }
    }
}
struct SummarySheet: View {
    @ObservedObject var model: Model
    var body: some View {
        let s = model.shown, kinds = Dictionary(grouping: s.objects, by: \.kind).mapValues(\.count);
        return SheetFrame(title: "Scene Report", width: 420, height: 440, done: { model.lab = nil }) {
            Form {
                LabeledContent("Objects", value: "\(s.objects.count)");
                ForEach(Kind.allCases.filter { kinds[$0] != nil }) {
                    LabeledContent($0.rawValue.capitalized, value: "\(kinds[$0]!)")
                };
                LabeledContent(
                    "Mesh triangles",
                    value: s.objects.compactMap { $0.mesh.flatMap { s.meshes[$0] } }.reduce(0) {
                        $0 + $1.triangles.count / 3
                    }.formatted());
                LabeledContent(
                    "Terrain heights", value: s.objects.compactMap(\.terrain).reduce(0) { $0 + $1.h.count }.formatted());
                LabeledContent("Pictures", value: "\(s.pictures.count)");
                LabeledContent("Animation tracks", value: "\(s.timeline.tracks.count)");
                LabeledContent("Animation keys", value: "\(s.timeline.tracks.reduce(0) { $0 + $1.keys.times.count })")
            }.formStyle(.grouped)
        }
    }
}

// MARK: motion
struct MotionLab: View {
    @ObservedObject var model: Model; @State private var track: UUID?;
    @State private var boards: [(Double, CGImage)] = []; @State private var frames = 12; @State private var drawing = 0
    var length: Double { max(0.01, model.scene.timeline.duration) }
    func name(_ t: Track) -> String {
        "\(t.object.flatMap { model.scene[$0]?.name } ?? "Scene") · \(t.keys.kind.rawValue)"
    }
    var body: some View {
        SheetFrame(title: "Motion Lab", width: 1060, height: 700, done: { model.lab = nil }) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading) {
                    TransportBar(model: model);
                    List(selection: $track) {
                        ForEach(model.scene.timeline.tracks) { t in
                            HStack {
                                Text(name(t)).lineLimit(1).frame(width: 190, alignment: .leading);
                                GeometryReader { g in
                                    ZStack {
                                        Rectangle().fill(.quaternary).frame(height: 2);
                                        ForEach(t.keys.times.indices, id: \.self) { k in
                                            KeyMark(x: t.keys.times[k] / length * g.size.width) { x in
                                                let to = max(0, min(length, x / g.size.width * length));
                                                model.edit("Move Key") { s in
                                                    if let i = s.timeline.tracks.firstIndex(where: { $0.id == t.id }) {
                                                        s.timeline.tracks[i].keys.move(k, to: to)
                                                    }
                                                }
                                            } delete: {
                                                model.edit("Delete Key") { s in
                                                    if let i = s.timeline.tracks.firstIndex(where: { $0.id == t.id }) {
                                                        s.timeline.tracks[i].keys.remove(k);
                                                        if s.timeline.tracks[i].keys.times.isEmpty {
                                                            s.timeline.tracks.remove(at: i)
                                                        }
                                                    }
                                                }
                                            } go: {
                                                model.setTime(t.keys.times[k])
                                            }
                                        };
                                        Rectangle().fill(Color.accentColor).frame(width: 1).position(
                                            x: model.time / length * g.size.width, y: g.size.height / 2)
                                    }
                                }.frame(height: 28)
                            }.tag(t.id)
                        }
                    }.overlay {
                        if model.scene.timeline.tracks.isEmpty {
                            ContentUnavailableView(
                                "No Keys Yet", systemImage: "diamond",
                                description: Text("Move the time, change something, then choose Add Key."))
                        }
                    }
                    HStack {
                        Text("Storyboard").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary);
                        Stepper("\(frames) frames", value: $frames, in: 4...60, step: 4);
                        Button("Draw Again") { drawing += 1 }
                    };
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104))]) {
                            ForEach(boards.indices, id: \.self) { i in
                                Button {
                                    model.setTime(boards[i].0)
                                } label: {
                                    VStack(spacing: 4) {
                                        Image(decorative: boards[i].1, scale: 1).resizable().aspectRatio(
                                            contentMode: .fit
                                        ).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous));
                                        Text(String(format: "%.2f s", boards[i].0)).font(.caption2)
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }.frame(height: 230)
                }.padding().task(id: "\(frames) \(drawing)") { await draw() }; Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        LivePreview(
                            scene: {
                                var s = model.shown; s.timeline = Timeline(); return s
                            }(), samples: model.playing ? 1 : 8
                        ).aspectRatio(
                            CGFloat(model.scene.render.width) / CGFloat(max(1, model.scene.render.height)),
                            contentMode: .fit)
                        if let i = model.scene.timeline.tracks.firstIndex(where: { $0.id == track }) {
                            let t = model.scene.timeline.tracks[i];
                            Text(name(t)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary);
                            Text("Time curve").foregroundStyle(.secondary);
                            CurveEditor(
                                c: Binding {
                                    model.scene.timeline.tracks.indices.contains(i)
                                        ? model.scene.timeline.tracks[i].curve : t.curve
                                } set: { v in
                                    model.edit("Time Curve", live: true) { $0.timeline.tracks[i].curve = v }
                                }, label: "Time curve"
                            ).frame(height: 150);
                            HStack {
                                Menu("Curve") {
                                    ForEach(timeCurves, id: \.0) { c in
                                        Button(c.0) { model.edit("Time Curve") { $0.timeline.tracks[i].curve = c.1 } }
                                    }
                                };
                                Button("More Points") {
                                    model.edit("Time Curve") { s in
                                        let c = s.timeline.tracks[i].curve, n = min(33, c.count * 2 - 1);
                                        s.timeline.tracks[i].curve = (0..<n).map {
                                            curveValue(c, Float($0) / Float(n - 1))
                                        }
                                    }
                                }
                            };
                            HStack {
                                Button("Twice as Slow") {
                                    model.edit("Scale Time") { $0.timeline.tracks[i].keys.scale(2) }
                                };
                                Button("Twice as Fast") {
                                    model.edit("Scale Time") { $0.timeline.tracks[i].keys.scale(0.5) }
                                }
                            };
                            Button("Delete Track", role: .destructive) {
                                model.edit("Delete Track") { $0.timeline.tracks.remove(at: i) }
                            }
                        } else {
                            Text("Choose a track to shape its timing.").foregroundStyle(.secondary)
                        }
                        Divider(); Text("Add key at this time").foregroundStyle(.secondary);
                        HStack {
                            ForEach([TrackKind.camera, .sky], id: \.self) { k in
                                Button(k.rawValue) {
                                    let t = model.time; model.edit("Add Key") { $0.key(k, nil, at: t) }
                                }
                            }
                        };
                        if let o = model.primary {
                            Text(o.name);
                            HStack {
                                ForEach(
                                    [TrackKind.transform, .material] + (o.kind == .light ? [.light] : [])
                                        + (o.kind == .terrain ? [.terrain] : []), id: \.self
                                ) { k in
                                    Button(k.rawValue) {
                                        let t = model.time; model.edit("Add Key") { $0.key(k, o.id, at: t) }
                                    }
                                }
                            }
                        }
                        Picker("Frames per second", selection: model.bind(\.timeline.fps, "Frame Rate")) {
                            ForEach([10, 12, 15, 24, 25, 30, 50, 60], id: \.self) { Text("\($0)").tag($0) }
                        }
                    }.padding()
                }.frame(width: 320)
            }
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
    let x: CGFloat; let move: (CGFloat) -> Void, delete: () -> Void, go: () -> Void; @State private var d: CGFloat = 0
    var body: some View {
        GeometryReader { g in
            Rectangle().fill(.orange).frame(width: 9, height: 9).rotationEffect(.degrees(45)).position(
                x: x + d, y: g.size.height / 2
            ).gesture(
                DragGesture(minimumDistance: 2).onChanged { d = $0.translation.width }.onEnded {
                    let n = x + $0.translation.width; d = 0; move(n)
                }
            ).onTapGesture(perform: go).contextMenu { Button("Delete Key", role: .destructive, action: delete) }
        }
    }
}
