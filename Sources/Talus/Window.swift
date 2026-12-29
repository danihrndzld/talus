import SwiftUI
import TalusCore
import simd

struct MainView: View {
    @ObservedObject var model: Model; @Environment(\.undoManager) private var undo
    @AppStorage("tab") private var tab = "Object"; @AppStorage("panels") private var panels = true
    var body: some View {
        VStack(spacing: 0) {
            Strip(model: model).frame(height: Size.bar).frame(maxWidth: .infinity, alignment: .leading).background(.bar)
            Divider()
            HSplitView {
                if panels { LeftPanel(model: model).frame(minWidth: 200, idealWidth: 220, maxWidth: 300) }
                Viewport(model: model, run: model.run).frame(
                    minWidth: 380, maxWidth: .infinity, minHeight: 260, maxHeight: .infinity
                ).layoutPriority(1).overlay(alignment: .bottomLeading) { ResultCard(model: model, run: model.run) }
                    .overlay(alignment: .topTrailing) { StatusStack(model: model) }.overlay {
                        if model.showKeys { KeyGuide { model.showKeys = false } }
                    }
                if panels {
                    VStack(spacing: 0) {
                        Picker("Inspector", selection: $tab) {
                            ForEach(["Object", "Material", "Sky", "Scene"], id: \.self) { Text($0) }
                        }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, Size.margin).padding(
                            .vertical, 12);
                        ScrollView {
                            Group {
                                switch tab {
                                case "Material": MaterialPanel(model: model);
                                case "Sky": SkyPanel(model: model);
                                case "Scene": ScenePanel(model: model);
                                default: ObjectPanel(model: model)
                                }
                            }.padding(.horizontal, Size.margin).padding(.bottom, Size.margin)
                        }
                    }.frame(minWidth: 320, idealWidth: 340, maxWidth: 420)
                }
            }
            if model.showTimeline {
                Divider(); TransportBar(model: model).padding(.horizontal, 12).frame(height: Size.bar).background(.bar)
            }
        }
        .frame(minWidth: 980, minHeight: 620)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("Room", selection: $model.room) { ForEach(Room.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented)
            }
            ToolbarItemGroup {
                Picker("Tool", selection: $model.tool) {
                    ForEach(Tool.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                }.pickerStyle(.segmented).help("Move, rotate or scale with the axis handles")
                Menu {
                    Picker("View", selection: $model.viewKind) {
                        ForEach(ViewKind.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(model.viewKind.rawValue, systemImage: model.viewKind.symbol).labelStyle(.titleAndIcon)
                }.help("Choose a view");
                Menu {
                    Picker("Display", selection: $model.display) {
                        ForEach(Display.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(model.display.short, systemImage: "square.on.circle").labelStyle(.titleAndIcon)
                }.help("Rendered picture, wireframe or both")
                Menu {
                    Button("Render Options…") { model.lab = .options };
                    Button("Draw Render Area") { model.drawRegion() };
                    if model.region != nil { Button("Clear Render Area") { model.region = nil } }; Divider();
                    Button("Render Animation…") { model.lab = .movie }
                } label: {
                    Label("Render", systemImage: "camera.aperture").labelStyle(.titleAndIcon)
                } primaryAction: {
                    model.render()
                }.menuStyle(.button).buttonStyle(.borderedProminent).help("Render the final picture. Hold for more.")
                Button {
                    model.showHistory.toggle()
                } label: {
                    Label("Render History", systemImage: "photo.stack")
                }.help("Pictures you rendered before").popover(isPresented: $model.showHistory, arrowEdge: .bottom) {
                    HistoryView(model: model)
                }
            }
        }
        .onAppear {
            model.undo = undo
            #if DEBUG
                SelfCheck.model = model
            #endif
        }.onChange(of: undo) { _, u in model.undo = u }.onChange(of: model.room) { old, new in
            if new == .sky { tab = "Sky" } else if old == .sky && tab == "Sky" { tab = "Object" }
        }
        .focusedSceneObject(model)
        .sheet(item: $model.lab) { l in
            switch l {
            case .terrain: TerrainLab(model: model);
            case .material: MaterialLab(model: model);
            case .sky: SkyLab(model: model);
            case .mesh: MeshLab(model: model);
            case .motion: MotionLab(model: model);
            case .pictures: PictureLab(model: model);
            case .options: RenderOptionsSheet(model: model);
            case .movie: MovieSheet(model: model);
            case .replicate: ReplicateSheet(model: model);
            case .randomize: RandomizeSheet(model: model);
            case .summary: SummarySheet(model: model)
            }
        }
        .onDisappear { model.run.stop() }
        .dropDestination(for: URL.self) { u, _ in
            Files.importFiles(u, model); return true
        }
    }
}

// MARK: tool strip
struct Strip: View {
    @ObservedObject var model: Model; @State private var objects = false; @State private var skies = false
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Size.margin) {
                switch model.room {
                case .create: create;
                case .edit: edit;
                case .sky: sky
                }
            }.buttonStyle(ToolStyle()).menuStyle(.button).fixedSize().padding(.horizontal, 12)
                .frame(height: Size.bar)
        }
    }
    @ViewBuilder var create: some View {
        HStack(spacing: 2) {
            Menu {
                Button("Water") { plane("Water", "water", 0) }; Button("Ground") { plane("Ground", "", 0) };
                Button("Cloud Layer") { plane("Clouds", "cloud", 220) }; Divider();
                Button("Water Volume") { slab("Water Volume", "water", -10, 20) };
                Button("Cloud Volume") { slab("Cloud Volume", "cloud", 200, 40) }
            } label: {
                title("Planes", Glyph.water.image)
            }
            Menu {
                ForEach(LandForm.allCases) { f in Button(f.rawValue) { model.createTerrain(f) } }; Divider();
                Menu("Symmetrical Lattice") {
                    ForEach(LandForm.allCases) { f in Button(f.rawValue) { model.createTerrain(f, lattice: true) } }
                }
            } label: {
                title("Terrain", Glyph.terrain.image)
            } primaryAction: {
                model.createTerrain(.mountains)
            }
            ToolButton("Stone", Glyph.stone.image) { model.createStone() }
        }
        HStack(spacing: 2) {
            ForEach([Kind.sphere, .torus, .cylinder, .cube, .pyramid, .cone, .disc, .square]) { k in
                ToolButton(k.rawValue.capitalized, k.glyph.image) { model.create(k) }
            }
            Menu {
                Button("Stretched Sphere") { shape(.sphere, V3(34, 14, 20)) };
                Button("Stretched Cylinder") { shape(.cylinder, V3(6, 50, 6)) };
                Button("Brick") { shape(.cube, V3(40, 10, 20)) };
                Button("Tall Pyramid") { shape(.pyramid, V3(14, 50, 14)) };
                Button("Tall Cone") { shape(.cone, V3(12, 50, 12)) };
                Button("Thin Ring") {
                    var o = Object(.torus, "Ring", Xform(scale: V3(40, 40, 40))); o.torusRadius = 0.08; model.add(o)
                }
            } label: {
                Image(systemName: "ellipsis")
            }.help("Stretched shapes").accessibilityLabel("Stretched shapes")
        }
        HStack(spacing: 2) {
            Menu {
                ForEach(LightKind.allCases) { k in
                    Button {
                        model.createLight(k)
                    } label: {
                        title(k.label, k.glyph.image)
                    }
                }
            } label: {
                title("Light", Glyph.radialLight.image)
            } primaryAction: {
                model.createLight(.radial)
            }
            ToolButton("Path", Glyph.path.image) { model.create(.path) }
            ToolButton("Picture object", Image(systemName: "photo")) {
                for u in Panels.open(Files.pictures) { if let p = Files.picture(u) { model.createPicture(p) } }
            }
        }
        action("Library", "books.vertical") { objects.toggle() }.popover(isPresented: $objects) {
            ObjectLibrary(model: model)
        }
    }
    func title(_ t: String, _ i: Image) -> some View {
        Label {
            Text(t)
        } icon: {
            i
        }.labelStyle(.titleAndIcon)
    }
    func action(_ t: String, _ i: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { title(t, Image(systemName: i)) }
    }
    func plane(_ n: String, _ mat: String, _ y: Float) {
        var o = Object(.plane, n, Xform(pos: V3(0, y, 0), scale: V3(1, 1, 1))); o.material = find(mat);
        model.add(o, rest: false)
    }
    func slab(_ n: String, _ mat: String, _ y: Float, _ h: Float) {
        var o = Object(.slab, n, Xform(pos: V3(0, y, 0), scale: V3(1, h, 1))); o.material = find(mat);
        o.material.volume = true; model.add(o, rest: false)
    }
    func find(_ s: String) -> Material {
        Presets.materials.first { !s.isEmpty && $0.name.localizedCaseInsensitiveContains(s) }?.items.first ?? Presets
            .materials.flatMap(\.items).first { !s.isEmpty && $0.name.localizedCaseInsensitiveContains(s) }
            ?? Presets.materials[0].items[0]
    }
    func shape(_ k: Kind, _ s: V3) { let o = Object(k, nil, Xform(scale: s)); model.add(o) }
    @ViewBuilder var edit: some View {
        HStack(spacing: 2) {
            action("Materials Lab", "paintpalette") { model.lab = .material }.disabled(model.primary == nil)
            Button {
                model.lab = model.primary?.kind == .mesh ? .mesh : .terrain
            } label: {
                model.primary?.kind == .mesh
                    ? title("Mesh Editor", Glyph.mesh.image) : title("Terrain Editor", Glyph.terrain.image)
            }.disabled(![.terrain, .mesh].contains(model.primary?.kind))
        }
        HStack(spacing: 2) {
            Menu {
                ForEach(0..<3) { a in
                    Menu(["X", "Y", "Z"][a]) {
                        ForEach(Model.Edge.allCases, id: \.self) { e in Button(e.rawValue) { model.align(a, e) } };
                        Button("Distribute Evenly") { model.distribute(a) }
                    }
                }; Divider(); Button("Snap to Grid") { model.snapGrid() };
                Button("Drop to Ground") { model.toGround() }; Button("Drop to Land") { model.toLand() };
                Button("Move to World Centre") { model.toCentre() }; Button("Snap Together") { model.together() }
            } label: {
                title("Align", Image(systemName: "align.horizontal.left"))
            }
            Menu {
                ForEach(0..<3) { a in Button("Along \(["X", "Y", "Z"][a])") { model.flip(a) } }
            } label: {
                title("Flip", Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right"))
            }
            Menu {
                ForEach(["Position", "Rotation", "Size"], id: \.self) { p in Button(p) { model.resetTransform(p) } }
            } label: {
                title("Reset", Image(systemName: "arrow.counterclockwise"))
            }
            Menu {
                ForEach(Kind.allCases.filter { ![.group, .path, .plane, .slab].contains($0) }) { k in
                    Button {
                        model.convert(k)
                    } label: {
                        title(k.rawValue.capitalized, k.glyph.image)
                    }
                }
            } label: {
                title("Convert", Image(systemName: "arrow.triangle.swap"))
            }
        }
        HStack(spacing: 2) {
            action("Randomize…", "dice") { model.lab = .randomize }
            action("Replicate…", "plus.square.on.square") { model.lab = .replicate }
            ToolButton("Group", Glyph.group.image) { model.group() }
            ToolButton("Ungroup", Image(systemName: "square.on.square.dashed")) { model.ungroup() }
        }
        HStack(spacing: 6) {
            ToolButton("Snap to the grid while moving", Image(systemName: "square.grid.3x3"), on: model.snapToGrid) {
                model.snapToGrid.toggle()
            }.accessibilityAddTraits(model.snapToGrid ? .isSelected : [])
            TextField("Grid", value: $model.grid, format: .number).frame(width: 48).textFieldStyle(.roundedBorder)
                .help("Grid size").accessibilityLabel("Grid size")
        }
    }
    @ViewBuilder var sky: some View {
        HStack(spacing: 2) {
            action("Sky Library", "books.vertical") { skies.toggle() }.popover(isPresented: $skies) {
                SkyLibrary(model: model)
            }
            action("Sky Lab", "cloud.sun") { model.lab = .sky }
            action("Randomize", "dice") { model.edit("Randomize Sky") { SkyTools.randomize(&$0.sky) } }
        }
        HStack(spacing: 8) {
            SunDial(
                az: model.bind(\.sky.v.azimuth, "Sun Direction"), alt: model.bind(\.sky.v.altitude, "Sun Direction")
            ).frame(width: 32, height: 32)
            Text("Drag the sun").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}
/// Drag to set the sun: angle is the compass direction, distance from the centre is height.
struct SunDial: View {
    @Binding var az: Float; @Binding var alt: Float
    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2, k = CGFloat(1 - abs(alt) / 90) * r, a = CGFloat(az * deg);
            ZStack {
                Circle().fill(alt >= 0 ? Color.blue.opacity(0.45) : Color.indigo.opacity(0.35));
                Circle().stroke(.secondary);
                Circle().fill(alt >= 0 ? .yellow : .white).frame(width: r / 2.6, height: r / 2.6).position(
                    x: r + sin(a) * k, y: r - cos(a) * k)
            }.contentShape(Circle()).gesture(
                DragGesture(minimumDistance: 0).onChanged { d in
                    let x = d.location.x - r, y = r - d.location.y; az = Float(atan2(x, y)) / deg;
                    let e = Float(1 - min(1, hypot(x, y) / r)) * 90;
                    alt = NSEvent.modifierFlags.contains(.option) ? -e : e
                })
        }.help("Drag to move the sun. Hold Option for night.").accessibilityLabel("Sun direction").accessibilityValue(
            "\(Int(az)) degrees, height \(Int(alt))")
    }
}

// MARK: left column
struct LeftPanel: View {
    @ObservedObject var model: Model; @State private var search = ""
    var nano: Scene { var s = model.shown; s.timeline = Timeline(); return s }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if model.livePreview && model.viewKind != .camera {
                    LivePreview(scene: nano, samples: 3).aspectRatio(
                        CGFloat(model.scene.render.width) / CGFloat(max(1, model.scene.render.height)),
                        contentMode: .fit
                    ).help("Camera preview")
                }
                HStack(spacing: 4) {
                    pad("Orbit", "rotate.3d") { model.orbit($0, $1) };
                    pad("Pan", "hand.draw") { model.pan($0, $1, height: 500) };
                    pad("Turn", "arrow.triangle.turn.up.right.diamond") { model.turn($0, $1) };
                    pad("Closer", "plus.magnifyingglass") { model.dolly(-$1) }
                }
                HStack(spacing: 8) {
                    Text("Views").foregroundStyle(.secondary); ForEach(0..<4) { ViewSlot(model: model, i: $0) };
                    Spacer();
                    ToolButton("Frame the selection", Image(systemName: "viewfinder"), height: 24) { model.frame() }
                }
                TextField("Filter objects", text: $search).textFieldStyle(.roundedBorder)
            }.padding(.horizontal, 12)
            List(selection: $model.selection) {
                ForEach(rows, id: \.0.id) { o, depth in ObjectRow(model: model, o: o, depth: depth).tag(o.id) }
            }
            .listStyle(.sidebar).environment(\.defaultMinListRowHeight, 28).scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: UUID.self) { _ in
                Button("Group") { model.group() }; Button("Ungroup") { model.ungroup() };
                Button("Duplicate") { model.duplicate(Xform(scale: V3(1, 1, 1)), times: 1) };
                Button("Delete", role: .destructive) { model.delete() }
            }
        }.padding(.top, 12)
    }
    var rows: [(Object, Int)] {
        let all = model.shown.objects;
        if !search.isEmpty { return all.filter { $0.name.localizedCaseInsensitiveContains(search) }.map { ($0, 0) } };
        let kids = Dictionary(grouping: all, by: \.parent), ids = Set(all.map(\.id));
        var out: [(Object, Int)] = [], seen = Set<UUID>()
        func walk(_ o: Object, _ d: Int) {
            guard seen.insert(o.id).inserted else { return }; out.append((o, d));
            for c in kids[o.id] ?? [] { walk(c, d + 1) }
        }; for o in all where o.parent == nil || !ids.contains(o.parent!) { walk(o, 0) }; return out
    }
    func pad(_ t: String, _ i: String, _ f: @escaping (Float, Float) -> Void) -> some View {
        DragPad(symbol: i, act: f).help("Drag to \(t.lowercased())").accessibilityLabel(t)
    }
}
/// An object in the list. The eye shows under the pointer, and always on a hidden object.
struct ObjectRow: View {
    @ObservedObject var model: Model; let o: Object, depth: Int; @State private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            o.glyph.image.foregroundStyle(
                o.family == 0 ? Color.secondary : familyColors[max(0, min(8, o.family))].color
            ).frame(width: 20);
            Text(o.name).lineLimit(1).foregroundStyle(o.hidden ? .secondary : .primary);
            if o.boolean != .neutral {
                Text(["", "+", "−", "∩"][o.boolean.rawValue]).foregroundStyle(.secondary).help(o.boolean.label)
            }; Spacer(minLength: 0);
            if o.locked { Image(systemName: "lock.fill").foregroundStyle(.secondary).imageScale(.small) }
            Button {
                model.edit("Show or Hide") { $0[o.id]?.hidden.toggle() }
            } label: {
                Image(systemName: o.hidden ? "eye.slash" : "eye").frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(.secondary).opacity(hover || o.hidden ? 1 : 0)
                .accessibilityLabel(o.hidden ? "Show \(o.name)" : "Hide \(o.name)")
        }.padding(.leading, CGFloat(depth) * 14).frame(height: 28).contentShape(Rectangle()).onHover { hover = $0 }
    }
}
/// A numbered saved view. Resting the pointer on it shows what it looks like.
struct ViewSlot: View {
    @ObservedObject var model: Model; let i: Int; @State private var peek = false; @State private var over = false
    var body: some View {
        let v = model.scene.savedCameras[i];
        Button {
            v == nil ? model.store(i) : model.recall(i)
        } label: {
            Text("\(i + 1)").font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(
                v == nil ? Color.secondary : .white
            ).frame(width: 19, height: 19).background(Circle().fill(v == nil ? Color.clear : .accentColor)).overlay(
                Circle().strokeBorder(.secondary.opacity(v == nil ? 0.6 : 0)))
        }.buttonStyle(.plain).help(v == nil ? "Save this view (⌥⇧\(i + 1))" : "Go to this view (⌥\(i + 1))")
            .accessibilityLabel(v == nil ? "Save view \(i + 1)" : "Go to view \(i + 1)").contextMenu {
                Button("Save Current View Here") { model.store(i) };
                Button("Clear") { model.edit("Clear View") { $0.savedCameras[i] = nil } }
            }
            .onHover {
                over = $0; if !$0 { peek = false }
            }.task(id: over) {
                guard over, v != nil else { return }; try? await Task.sleep(for: .seconds(0.4));
                if !Task.isCancelled { peek = true }
            }
            .popover(isPresented: $peek, arrowEdge: .bottom) {
                if let v {
                    LivePreview(
                        scene: {
                            var s = model.shown; s.camera.v = v; s.timeline = Timeline(); return s
                        }(), samples: 3
                    ).frame(
                        width: 220,
                        height: 220 * CGFloat(model.scene.render.height) / CGFloat(max(1, model.scene.render.width))
                    ).padding(6)
                }
            }
    }
}
struct DragPad: View {
    let symbol: String, act: (Float, Float) -> Void; @State private var last = CGSize.zero;
    @State private var hover = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 15)).frame(maxWidth: .infinity).frame(height: Size.button)
            .background(
                .primary.opacity(hover ? 0.1 : 0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            ).onHover { hover = $0 }.contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 0).onChanged { d in
                    act(Float(d.translation.width - last.width), Float(d.translation.height - last.height));
                    last = d.translation
                }.onEnded { _ in last = .zero })
    }
}

// MARK: inspectors
struct ObjectPanel: View {
    @ObservedObject var model: Model
    var body: some View {
        if let o = model.primary {
            VStack(alignment: .leading, spacing: 6) {
                TextField("Name", text: model.bind(o.id, \.name, "Rename", or: "", all: false)).textFieldStyle(
                    .roundedBorder);
                if model.selection.count > 1 {
                    Text("\(model.selection.count) objects selected. Shared settings change on all of them.").font(
                        .caption
                    ).foregroundStyle(.secondary)
                }
                Section2("Place and Size") {
                    Vec("Position", x(o, \.xf.pos, V3())); Vec("Rotation", x(o, \.xf.rot, V3()));
                    Vec("Size", x(o, \.xf.scale, V3(1, 1, 1)))
                }
                kindSection(o)
                Section2("Combine") {
                    Row("Boolean") {
                        Picker("Boolean", selection: model.bind(o.id, \.boolean, "Boolean", or: .neutral)) {
                            ForEach(BooleanOp.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden().help("Works between objects of one group")
                    }
                    if o.boolean == .negative {
                        Toggle(
                            "Cut surfaces keep this material",
                            isOn: model.bind(o.id, \.transferMaterial, "Transfer Material", or: false))
                    }
                }
                Section2("Links", open: false) {
                    ObjectMenu(model: model, label: "Parent", id: o.parent, not: o.id) { p in
                        model.edit("Link") { $0.reparent(o.id, to: p) }
                    }
                    if o.parent != nil {
                        HStack {
                            Toggle("Move", isOn: model.bind(o.id, \.inheritMove, "Link", or: true));
                            Toggle("Rotate", isOn: model.bind(o.id, \.inheritRotate, "Link", or: true));
                            Toggle("Size", isOn: model.bind(o.id, \.inheritScale, "Link", or: true))
                        }
                    }
                    ObjectMenu(model: model, label: "Look at", id: o.target, not: o.id) { p in
                        model.edit("Track") { $0[o.id]?.target = p }
                    };
                    ObjectMenu(model: model, label: "Follow path", id: o.followPath, not: o.id, only: .path) { p in
                        model.edit("Follow Path") { $0[o.id]?.followPath = p }
                    }
                    if o.followPath != nil {
                        Num("Along path", model.bind(o.id, \.pathPosition, "Path Position", or: 0));
                        Toggle("Turn with path", isOn: model.bind(o.id, \.alignToPath, "Align to Path", or: false))
                    }
                }
                Section2("Display", open: false) {
                    Row("Family") {
                        Picker("Family", selection: model.bind(o.id, \.family, "Family", or: 0)) {
                            ForEach(model.scene.families.indices, id: \.self) { Text(model.scene.families[$0]).tag($0) }
                        }.labelsHidden()
                    }; Toggle("Locked", isOn: model.bind(o.id, \.locked, "Lock", or: false));
                    Toggle("Hidden", isOn: model.bind(o.id, \.hidden, "Hide", or: false));
                    Toggle("Show as box", isOn: model.bind(o.id, \.showBox, "Show as Box", or: false));
                    TextField("Web link", text: model.bind(o.id, \.url, "Web Link", or: "")).textFieldStyle(
                        .roundedBorder
                    ).help("Used by the HTML image map")
                }
                Section2("Animation", open: false) {
                    Row("After last key") {
                        Picker("After the last key", selection: model.bind(o.id, \.loop, "Loop", or: .once)) {
                            ForEach(LoopMode.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden()
                    }
                    Button("Make Path From Motion") { model.edit("Make Path") { _ = $0.convertMotionToPath(o.id) } }
                        .disabled(
                            !model.scene.timeline.tracks.contains {
                                $0.object == o.id && $0.keys.kind == .transform && $0.keys.times.count > 1
                            })
                }
            }
        } else {
            ContentUnavailableView(
                "Nothing Selected", systemImage: "cursorarrow.click",
                description: Text("Click an object in the scene or in the list.")
            ).padding(.top, 60)
        }
    }
    func x<T>(_ o: Object, _ k: WritableKeyPath<Object, T>, _ d: T) -> Binding<T> {
        model.bind(o.id, k, "Transform", or: d, all: false)
    }
    @ViewBuilder func kindSection(_ o: Object) -> some View {
        switch o.kind {
        case .torus:
            Section2("Torus") {
                Num("Tube thickness", model.bind(o.id, \.torusRadius, "Torus Radius", or: 0.25), 0.01...0.5)
            }
        case .terrain:
            Section2("Terrain") {
                Button("Edit Terrain…") { model.lab = .terrain }; Toggle("Solid", isOn: t(o, \.solid, true));
                Toggle("Smooth", isOn: t(o, \.smooth, true)); Toggle("Mirrored lattice", isOn: t(o, \.lattice, false));
                Num("Clip below", t(o, \.clipLow, 0)); Num("Clip above", t(o, \.clipHigh, 1));
                Text("\(o.terrain?.n ?? 0) × \(o.terrain?.n ?? 0) heights").foregroundStyle(.secondary)
            }
        case .mesh:
            Section2("Mesh") {
                Button("Edit Mesh…") { model.lab = .mesh };
                if let m = o.mesh.flatMap({ model.scene.meshes[$0] }) {
                    Text("\(m.triangles.count / 3) triangles").foregroundStyle(.secondary)
                }
            }
        case .path:
            Section2("Path") {
                Toggle("Closed", isOn: model.bind(o.id, \.closed, "Close Path", or: false));
                HStack {
                    Button("Add Point") {
                        model.edit("Add Point") { s in
                            guard var q = s[o.id], let l = q.points.last else { return };
                            let d = q.points.count > 1 ? l - q.points[q.points.count - 2] : V3(10, 0, 0);
                            q.points.append(l + d); s[o.id] = q
                        }
                    };
                    Button("Remove Last") {
                        model.edit("Remove Point") {
                            if ($0[o.id]?.points.count ?? 0) > 2 { $0[o.id]?.points.removeLast() }
                        }
                    }
                }; Text("Drag the white points in the view.").font(.caption).foregroundStyle(.secondary)
            }
        case .light:
            if let l = o.light {
                Section2("Light") {
                    Row("Kind") {
                        Picker("Kind", selection: g(o, \.kind, .radial)) {
                            ForEach(LightKind.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden()
                    }; Tint("Colour", g(o, \.v.color, V3(1, 1, 1))); Num("Brightness", g(o, \.v.intensity, 1), -4...10);
                    Num("Softness", g(o, \.v.softness, 0));
                    Choice("Falloff", g(o, \.falloff, 2), ["None", "Linear", "Squared", "Ranged"]);
                    Num("Range", g(o, \.v.range, 40), 1...500); Num("Visible beam", g(o, \.v.visible, 0));
                    Toggle("Casts shadows", isOn: g(o, \.castShadows, true));
                    if l.v.visible > 0 { Toggle("Shadows inside beam", isOn: g(o, \.volumeShadows, false)) }
                    Row("Gel") {
                        HStack {
                            if let q = l.gel {
                                TextureButton(
                                    model: model,
                                    texture: Binding {
                                        q
                                    } set: { n in
                                        g(o, \.gel, nil).wrappedValue = n
                                    });
                                Button("Remove") { g(o, \.gel, nil).wrappedValue = nil }
                            } else {
                                Button("Add") { g(o, \.gel, nil).wrappedValue = Presets.textures[0].items[0] }
                            }
                        }
                    }
                }
            }
        default: EmptyView()
        }
    }
    func t<T>(_ o: Object, _ k: WritableKeyPath<Terrain, T>, _ d: T) -> Binding<T> {
        Binding {
            model.shown[o.id]?.terrain?[keyPath: k] ?? d
        } set: { v in
            model.edit("Terrain Setting", live: true) { $0[o.id]?.terrain?[keyPath: k] = v }
        }
    }
    func g<T>(_ o: Object, _ k: WritableKeyPath<Light, T>, _ d: T) -> Binding<T> {
        Binding {
            model.shown[o.id]?.light?[keyPath: k] ?? d
        } set: { v in
            model.edit("Light Setting", live: true) { s in
                for i in s.objects.indices where s.objects[i].id == o.id || model.selection.contains(s.objects[i].id) {
                    s.objects[i].light?[keyPath: k] = v
                }
            }
        }
    }
}
struct ObjectMenu: View {
    @ObservedObject var model: Model; let label: String, id: UUID?, not: UUID?; var only: Kind? = nil;
    let set: (UUID?) -> Void
    var body: some View {
        Row(label) {
            Picker(
                label,
                selection: Binding {
                    id
                } set: {
                    set($0)
                }
            ) {
                Text("None").tag(UUID?.none);
                ForEach(model.shown.objects.filter { $0.id != not && (only == nil || $0.kind == only) }) {
                    Text($0.name).tag(UUID?.some($0.id))
                }
            }.labelsHidden()
        }
    }
}
struct MaterialPanel: View {
    @ObservedObject var model: Model; @ObservedObject private var mine = Libraries.materials
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let o = model.primary {
                HStack {
                    Thumb(Thumbs.key(o.material), 84) { [m = o.material, p = model.scene.pictures] in
                        Stage.material(m, p)
                    };
                    VStack(alignment: .leading) {
                        TextField("Name", text: model.bind(o.id, \.material.name, "Rename Material", or: ""))
                            .textFieldStyle(.roundedBorder);
                        Button("Edit in Materials Lab…") { model.lab = .material };
                        Button("Add to Library") { mine.add(o.material.name, o.material) }
                    }
                }
                Section2("Quick Settings") {
                    Tint("Diffuse", model.bind(o.id, \.material.v.diffuseColor, "Colour", or: V3()));
                    ForEach([Channel.diffusion, .specularity, .transparency, .reflection, .refraction, .bump]) { c in
                        Num(
                            c.label,
                            Binding {
                                model.shown[o.id]?.material.v[c] ?? 0
                            } set: { v in
                                model.edit(c.label, live: true) { $0[o.id]?.material.v[c] = v }
                            }, c.range)
                    }
                }
            } else {
                Text("Select an object, then click a material.").foregroundStyle(.secondary)
            }
            ForEach(mine.groups, id: \.self) { g in
                Section2(g) { grid(mine.items.filter { $0.group == g }.map { ($0.value, $0.id) }) }
            };
            ForEach(Presets.materials) { g in
                Section2(g.name, open: g.id == Presets.materials[0].id) { grid(g.items.map { ($0, nil) }) }
            }
            HStack {
                Button("Import…") { Files.importPresets(model) };
                Button("Export Mine…") { mine.export() }.disabled(mine.items.isEmpty)
            }; if let e = mine.error { Text(e).foregroundStyle(.red) }
        }
    }
    func grid(_ l: [(Material, UUID?)]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 12)], spacing: 14) {
            ForEach(l.indices, id: \.self) { i in
                let m = l[i].0;
                Button {
                    model.setMaterial(m)
                } label: {
                    Tile(m.name, Thumbs.key(m), 60, chosen: model.primary?.material == m) { Stage.material(m) }
                }.buttonStyle(.plain).disabled(model.selection.isEmpty).help(m.name).contextMenu {
                    if let id = l[i].1 { Button("Delete", role: .destructive) { mine.delete(id) } }
                }
            }
        }
    }
}
struct SkyPanel: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button("Sky Lab…") { model.lab = .sky };
                Button("Add to Library") { Libraries.skies.add(model.shown.sky.name, model.shown.sky) }
            }; Section2("Sun") { SkyTools.sun(model) }; Section2("Atmosphere", open: false) { SkyTools.air(model) };
            Section2("Clouds", open: false) { SkyTools.clouds(model) }
        }
    }
}
struct ScenePanel: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Section2("Camera") {
                Vec("Position", model.bind(\.camera.v.pos, "Camera"));
                Num("Direction", model.bind(\.camera.v.yaw, "Camera"), -180...180, digits: 1);
                Num("Tilt", model.bind(\.camera.v.pitch, "Camera"), -90...90, digits: 1);
                Num("Bank", model.bind(\.camera.v.bank, "Camera"), -180...180, digits: 1);
                Num("Field of view", model.bind(\.camera.v.fov, "Camera"), 5...150, digits: 1)
                ObjectMenu(model: model, label: "Look at", id: model.scene.camera.target, not: nil) { p in
                    model.edit("Track") { $0.camera.target = p }
                };
                ObjectMenu(model: model, label: "Attached to", id: model.scene.camera.parent, not: nil) { p in
                    model.edit("Attach Camera") { $0.camera.parent = p }
                };
                ObjectMenu(model: model, label: "Follow path", id: model.scene.camera.followPath, not: nil, only: .path)
                { p in model.edit("Follow Path") { $0.camera.followPath = p } };
                if model.scene.camera.followPath != nil {
                    Num("Along path", model.bind(\.camera.pathPosition, "Camera Path"));
                    Toggle(
                        "Travel along the path over the whole animation",
                        isOn: Binding {
                            model.scene.camera.travel
                        } set: { v in
                            model.edit("Camera Path") { $0.camera.travel = v }
                        })
                }
            }
            Section2("Picture") {
                Row("Size") {
                    HStack(spacing: 4) {
                        TextField(
                            "Width", value: model.bind(\.render.width, "Picture Size"), format: .number.grouping(.never)
                        );
                        Text("×");
                        TextField(
                            "Height", value: model.bind(\.render.height, "Picture Size"),
                            format: .number.grouping(.never));
                        Menu {
                            ForEach(
                                [
                                    (640, 480), (960, 540), (1280, 720), (1920, 1080), (2560, 1440), (3840, 2160),
                                    (1080, 1080), (1080, 1920), (2048, 1024),
                                ], id: \.0.description.hashValue.self
                            ) { s in
                                Button("\(s.0) × \(s.1)") {
                                    model.edit("Picture Size") {
                                        $0.render.width = s.0; $0.render.height = s.1
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "aspectratio")
                        }.fixedSize().help("Common sizes").accessibilityLabel("Common sizes")
                    }
                }.textFieldStyle(.roundedBorder).labelsHidden()
                Row("Smoothing") {
                    Picker("Smoothing", selection: model.bind(\.render.samples, "Smoothing")) {
                        ForEach([1, 4, 16, 36, 64, 144, 256], id: \.self) {
                            Text($0 == 1 ? "Off" : "\($0) rays per pixel").tag($0)
                        }
                    }.labelsHidden()
                }
                Stepper(
                    "Reflection depth: \(model.scene.render.maxDepth)", value: model.bind(\.render.maxDepth, "Depth"),
                    in: 0...12);
                Toggle("Textures", isOn: model.bind(\.render.textures, "Textures"));
                Toggle("Shadows", isOn: model.bind(\.render.shadows, "Shadows"));
                Toggle("Gamma correction", isOn: model.bind(\.render.gamma, "Gamma"));
                Toggle("Dither", isOn: model.bind(\.render.dither, "Dither"))
            }
            Section2("View Shows", open: false) {
                Row("Picture") {
                    Picker("Picture", selection: $model.mode) {
                        ForEach(RenderMode.allCases) { Text($0.label).tag($0) }
                    }.labelsHidden()
                }
                Toggle("Live rendering", isOn: $model.livePreview); Toggle("Only the selection", isOn: $model.solo)
            }
            Section2("Families", open: false) {
                ForEach(model.scene.families.indices, id: \.self) { i in
                    HStack {
                        Circle().fill(familyColors[min(8, i)].color).frame(width: 12, height: 12);
                        TextField("Family", text: model.bind(\.families[i], "Rename Family")).textFieldStyle(
                            .roundedBorder);
                        Button("Select") { model.select { $0.family == i } }
                    }
                }
            }
            Section2("Contents", open: false) {
                Button("Picture Library…") { model.lab = .pictures }; Button("Scene Report…") { model.lab = .summary }
            }
        }
    }
}

// MARK: libraries
struct ObjectLibrary: View {
    @ObservedObject var model: Model; @ObservedObject private var mine = Libraries.objects
    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                if !mine.items.isEmpty {
                    ForEach(mine.groups, id: \.self) { g in
                        Text(g).font(.headline);
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 12)], spacing: 14) {
                            ForEach(mine.items.filter { $0.group == g }) { i in
                                cell(i.name, "o\(i.id)") { i.value }.contextMenu {
                                    Button("Delete", role: .destructive) { mine.delete(i.id) }
                                }
                            }
                        }
                    }
                }
                ForEach(Presets.objects) { g in
                    Text(g.name).font(.headline);
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 12)], spacing: 14) {
                        ForEach(g.items.indices, id: \.self) { i in
                            let it = g.items[i]; cell(it.name, "p\(it.name)") { it.make(1) }
                        }
                    }
                }
                HStack {
                    Button("Add Selection") {
                        model.copy();
                        if let d = NSPasteboard.general.data(forType: Model.clip), let s = try? Scene.load(d) {
                            mine.add(model.primary?.name ?? "Object", s)
                        }
                    }.disabled(model.selection.isEmpty); Button("Import…") { Files.importPresets(model) };
                    Button("Export Mine…") { mine.export() }.disabled(mine.items.isEmpty)
                }; if let e = mine.error { Text(e).foregroundStyle(.red) }
            }.padding()
        }.frame(width: 460, height: 460)
    }
    func cell(_ n: String, _ key: String, _ s: @escaping () -> Scene) -> some View {
        Button {
            if let g = Presets.objects.flatMap(\.items).first(where: { "p\($0.name)" == key }) {
                model.insert(g.make(.random(in: 1...9999)), n)
            } else {
                model.insert(s(), n)
            }
        } label: {
            Tile(n, key, 80) { Stage.object(s()) }
        }.buttonStyle(.plain).help("Add \(n)")
    }
}
struct SkyLibrary: View {
    @ObservedObject var model: Model; @ObservedObject private var mine = Libraries.skies
    var body: some View {
        ScrollView {
            VStack(alignment: .leading) {
                if !mine.items.isEmpty { Text("My Skies").font(.headline); grid(mine.items.map { ($0.value, $0.id) }) };
                Text("Skies").font(.headline); grid(Presets.skies.map { ($0, nil) });
                HStack {
                    Button("Add Current") { mine.add(model.shown.sky.name, model.shown.sky) };
                    Button("Import…") { Files.importPresets(model) };
                    Button("Export Mine…") { mine.export() }.disabled(mine.items.isEmpty)
                }
            }.padding()
        }.frame(width: 440, height: 420)
    }
    func grid(_ l: [(Sky, UUID?)]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12)], spacing: 14) {
            ForEach(l.indices, id: \.self) { i in
                let k = l[i].0;
                Button {
                    model.edit("Choose Sky") { $0.sky = k }
                } label: {
                    Tile(k.name, "s" + Thumbs.key(k), 92, chosen: model.shown.sky == k) { Stage.sky(k) }
                }.buttonStyle(.plain).contextMenu {
                    if let id = l[i].1 { Button("Delete", role: .destructive) { mine.delete(id) } }
                }
            }
        }
    }
}

// MARK: timeline strip
struct TransportBar: View {
    @ObservedObject var model: Model
    var keys: [Double] {
        Array(
            Set(
                model.scene.timeline.tracks.filter {
                    model.selection.isEmpty || $0.object.map(model.selection.contains) ?? false
                }.flatMap { $0.keys.times })
        ).sorted()
    }
    var body: some View {
        HStack(spacing: 4) {
            ToolButton("Go to start", Image(systemName: "backward.end.fill"), height: 28) {
                model.setTime(0)
            }
            ToolButton("Previous key", Image(systemName: "backward.frame.fill"), height: 28) {
                model.setTime(keys.last { $0 < model.time - 1e-4 } ?? 0)
            }
            ToolButton(
                model.playing ? "Pause" : "Play", Image(systemName: model.playing ? "pause.fill" : "play.fill"),
                height: 28
            ) { model.play() }
            ToolButton("Next key", Image(systemName: "forward.frame.fill"), height: 28) {
                model.setTime(keys.first { $0 > model.time + 1e-4 } ?? model.scene.timeline.duration)
            }
            ToolButton("Go to end", Image(systemName: "forward.end.fill"), height: 28) {
                model.setTime(model.scene.timeline.duration)
            }
            GeometryReader { g in
                let d = max(0.01, model.scene.timeline.duration);
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary).frame(height: 6);
                    ForEach(keys, id: \.self) { k in
                        Rectangle().fill(.orange).frame(width: 7, height: 7).rotationEffect(.degrees(45)).position(
                            x: g.size.width * k / d, y: g.size.height / 2)
                    };
                    Capsule().fill(Color.accentColor).frame(width: 4, height: 18).position(
                        x: g.size.width * min(1, model.time / d), y: g.size.height / 2)
                }.contentShape(Rectangle()).gesture(
                    DragGesture(minimumDistance: 0).onChanged { model.setTime($0.location.x / g.size.width * d) })
            }.frame(height: 28).padding(.horizontal, 12).accessibilityLabel("Time")
            Text(String(format: "%.2f s", model.time)).monospacedDigit().frame(width: 56, alignment: .trailing);
            Text("of").padding(.horizontal, 4);
            TextField(
                "Length",
                value: Binding {
                    model.scene.timeline.duration
                } set: { v in
                    model.edit("Length") { $0.timeline.duration = max(0.1, min(3600, v)) }
                }, format: .number.precision(.fractionLength(0...2))
            ).frame(width: 46).textFieldStyle(.roundedBorder).accessibilityLabel("Length in seconds")
            Spacer().frame(width: 12)
            Button("Add Key", systemImage: "diamond.fill") { model.addKey() }.help(
                "Remember the selection here, or the camera and sky when nothing is selected");
            Toggle("Auto", isOn: $model.autoKey).toggleStyle(.checkbox).padding(.horizontal, 8)
                .help("Add a key after every change");
            if model.lab != .motion { Button("Motion Lab…") { model.lab = .motion } }
        }
    }
}
