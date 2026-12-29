import SwiftUI
import TalusCore
import simd

// The same items show in the toolbar, in the menu bar and in the inspector.

/// Everything that makes land, water or clouds.
struct LandItems: View {
    let model: Model
    var body: some View {
        ForEach(LandForm.allCases) { f in Button(f.rawValue) { model.createTerrain(f) } }
        Menu("Mirrored Lattice") {
            ForEach(LandForm.allCases) { f in Button(f.rawValue) { model.createTerrain(f, lattice: true) } }
        }
        Divider()
        Button("Stone") { model.createStone() }
        Divider()
        Button("Ground") { plane("Ground", "", 0) }
        Button("Water") { plane("Water", "water", 0) }
        Button("Cloud Layer") { plane("Clouds", "cloud", 220) }
        Button("Water Volume") { slab("Water Volume", "water", -10, 20) }
        Button("Cloud Volume") { slab("Cloud Volume", "cloud", 200, 40) }
    }
    private func plane(_ n: String, _ mat: String, _ y: Float) {
        var o = Object(.plane, n, Xform(pos: V3(0, y, 0), scale: V3(1, 1, 1)))
        o.material = find(mat)
        model.add(o, rest: false)
    }
    private func slab(_ n: String, _ mat: String, _ y: Float, _ h: Float) {
        var o = Object(.slab, n, Xform(pos: V3(0, y, 0), scale: V3(1, h, 1)))
        o.material = find(mat)
        o.material.volume = true
        model.add(o, rest: false)
    }
    private func find(_ s: String) -> Material {
        func fits(_ n: String) -> Bool { !s.isEmpty && n.localizedCaseInsensitiveContains(s) }
        return Presets.materials.first { fits($0.name) }?.items.first
            ?? Presets.materials.flatMap(\.items).first { fits($0.name) } ?? Presets.materials[0].items[0]
    }
}
struct ShapeItems: View {
    let model: Model
    static let kinds = [Kind.sphere, .torus, .cylinder, .cube, .pyramid, .cone, .disc, .square]
    var body: some View {
        ForEach(Self.kinds) { k in Pictured(k.rawValue.capitalized, k.glyph.image) { model.create(k) } }
        Menu("Stretched") {
            Button("Sphere") { shape(.sphere, V3(34, 14, 20)) }
            Button("Cylinder") { shape(.cylinder, V3(6, 50, 6)) }
            Button("Brick") { shape(.cube, V3(40, 10, 20)) }
            Button("Tall Pyramid") { shape(.pyramid, V3(14, 50, 14)) }
            Button("Tall Cone") { shape(.cone, V3(12, 50, 12)) }
            Button("Thin Ring") {
                var o = Object(.torus, "Ring", Xform(scale: V3(40, 40, 40)))
                o.torusRadius = 0.08
                model.add(o)
            }
        }
        Divider()
        Pictured("Path", Glyph.path.image) { model.create(.path) }
        Pictured("Picture…", Image(systemName: "photo")) {
            for u in Panels.open(Files.pictures) { if let p = Files.picture(u) { model.createPicture(p) } }
        }
    }
    private func shape(_ k: Kind, _ s: V3) { model.add(Object(k, nil, Xform(scale: s))) }
}
struct LightItems: View {
    let model: Model
    var body: some View {
        ForEach(LightKind.allCases) { k in Pictured(k.label, k.glyph.image) { model.createLight(k) } }
    }
}
/// A menu item with its icon.
struct Pictured: View {
    let name: String, icon: Image, act: () -> Void
    init(_ n: String, _ i: Image, _ a: @escaping () -> Void) {
        name = n
        icon = i
        act = a
    }
    var body: some View {
        Button(action: act) {
            Label {
                Text(name)
            } icon: {
                icon
            }
        }
    }
}

struct AlignItems: View {
    let model: Model
    var body: some View {
        ForEach(0..<3) { a in
            Menu(["X", "Y", "Z"][a]) {
                ForEach(Model.Edge.allCases, id: \.self) { e in Button(e.rawValue) { model.align(a, e) } }
                Button("Distribute Evenly") { model.distribute(a) }
            }
        }
        Divider()
        Button("Snap to Grid") { model.snapGrid() }
        Button("Snap Together") { model.together() }
        Button("Move to World Center") { model.toCentre() }
    }
}
struct FlipItems: View {
    let model: Model
    var body: some View {
        ForEach(0..<3) { a in Button("Along \(["X", "Y", "Z"][a])") { model.flip(a) } }
    }
}
struct ResetItems: View {
    let model: Model
    var body: some View {
        ForEach(["Position", "Rotation", "Size"], id: \.self) { p in Button(p) { model.resetTransform(p) } }
    }
}
struct ConvertItems: View {
    let model: Model
    var body: some View {
        ForEach(Kind.allCases.filter { ![.group, .path, .plane, .slab].contains($0) }) { k in
            Pictured(k.rawValue.capitalized, k.glyph.image) { model.convert(k) }
        }
    }
}
/// The user's own presets, each kind to a file. The panels show them, and this saves them.
struct ExportItems: View {
    @ObservedObject private var materials = Libraries.materials
    @ObservedObject private var skies = Libraries.skies
    @ObservedObject private var objects = Libraries.objects
    var body: some View {
        Button("Materials…") { materials.export() }.disabled(materials.items.isEmpty)
        Button("Skies…") { skies.export() }.disabled(skies.items.isEmpty)
        Button("Objects…") { objects.export() }.disabled(objects.items.isEmpty)
    }
}
/// The view, how it is drawn, and the saved views.
struct ViewItems: View {
    @ObservedObject var model: Model
    var body: some View {
        Picker(
            "View",
            selection: Binding {
                model.viewKind
            } set: {
                model.see($0)
            }
        ) {
            ForEach(ViewKind.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
        }.pickerStyle(.inline)
        DisplayItems(model: model)
        Section("Saved Views") {
            ForEach(0..<4) { i in
                if model.scene.savedCameras[i] != nil { Button("View \(i + 1)") { model.recall(i) } }
            }
            Menu("Save This View As") { ForEach(0..<4) { i in Button("View \(i + 1)") { model.store(i) } } }
        }
    }
}
struct DisplayItems: View {
    @ObservedObject var model: Model
    var body: some View {
        Picker("Display", selection: $model.display) {
            ForEach(Display.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.inline)
        Picker("Picture Shows", selection: $model.mode) {
            ForEach(RenderMode.allCases) { Text($0.label).tag($0) }
        }.pickerStyle(.menu)
        Toggle("Live Rendering", isOn: $model.livePreview)
        Toggle("Only the Selection", isOn: $model.solo)
    }
}
struct ToolItems: View {
    @ObservedObject var model: Model
    var body: some View {
        Picker("Tool", selection: $model.tool) {
            ForEach(Tool.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
        }.pickerStyle(.inline).labelsHidden()
    }
}
/// What objects catch on while you drag them.
struct SnapItems: View {
    @ObservedObject var model: Model
    var body: some View {
        Toggle("Magnet", isOn: $model.magnet).help("Hold things at what they touch while you drag them (N)")
        Divider()
        Toggle("Snap to Grid While Moving", isOn: $model.snapToGrid)
        Picker("Grid Size", selection: $model.grid) {
            ForEach(Array(Set([0.5, 1, 2, 5, 10, 20, 50, model.grid])).sorted(), id: \.self) {
                Text($0.formatted()).tag($0)
            }
        }
    }
}
