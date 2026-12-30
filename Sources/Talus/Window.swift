import SwiftUI
import TalusCore
import simd

struct MainView: View {
    @ObservedObject var model: Model; @Environment(\.undoManager) private var undo;
    @Environment(\.openWindow) private var openWindow; @State private var library = false
    var body: some View {
        NavigationSplitView(
            columnVisibility: Binding {
                model.sidebar ? .all : .detailOnly
            } set: {
                model.sidebar = $0 != .detailOnly
            }
        ) {
            Sidebar(model: model).navigationSplitViewColumnWidth(min: 192, ideal: 232, max: 344)
        } detail: {
            canvas.inspector(isPresented: $model.inspector) {
                Inspector(model: model).inspectorColumnWidth(min: Size.panel, ideal: 336, max: 448)
            }
        }
        .frame(minWidth: 720, minHeight: 480)
        .toolbar(id: "main") {
            adding; changing; finishing
        }
        .onAppear {
            model.undo = undo
            #if DEBUG
                SelfCheck.model = model
            #endif
        }.onChange(of: undo) { _, u in model.undo = u }
        .onChange(of: model.showKeys) { _, asked in
            if asked { openWindow(id: "keys"); model.showKeys = false }
        }
        .sheet(item: $model.sheet) { l in
            switch l {
            case .options: RenderOptionsSheet(model: model)
            case .movie: MovieSheet(model: model)
            case .replicate: ReplicateSheet(model: model)
            case .randomize: RandomizeSheet(model: model)
            }
        }
        .onDisappear {
            model.run.stop(); model.closeEditors(); if Front.shared.model === model { Front.shared.show(nil) }
        }
        .dropDestination(for: URL.self) { u, _ in
            Files.importFiles(u, model); return true
        }
    }
    private var canvas: some View {
        VStack(spacing: 0) {
            Viewport(model: model, run: model.run).frame(
                minWidth: 320, maxWidth: .infinity, minHeight: 200, maxHeight: .infinity
            ).overlay(alignment: .bottomLeading) { ResultCard(model: model, run: model.run).padding(Space.l) }
                .overlay(alignment: .topTrailing) {
                    VStack(alignment: .trailing, spacing: Space.l) {
                        AxisBall(model: model); StatusStack(model: model)
                    }.padding(Space.l)
                }.overlay(alignment: .topLeading) { ViewLabel(model: model).padding(Space.l) }
                .overlay(alignment: .bottomTrailing) { ViewButtons(model: model).padding(Space.l) }
                .overlay(alignment: .bottom) {
                    ZStack {
                        if model.hints { Hints(run: model.run, flat: model.viewKind.isOrtho).transition(.opacity) }
                    }.padding(.bottom, Space.l + Space.xs).animation(.quick, value: model.hints)
                }
            if model.showTimeline { Divider(); TransportBar(model: model) }
        }
    }
    @ToolbarContentBuilder private var adding: some CustomizableToolbarContent {
        ToolbarItem(id: "land") {
            Menu {
                LandItems(model: model)
            } label: {
                icon("Land", Glyph.terrain.image)
            }
            .help("Add land, stone, water or clouds")
        }
        ToolbarItem(id: "shape") {
            Menu {
                ShapeItems(model: model)
            } label: {
                icon("Shape", Glyph.cube.image)
            }
            .help("Add a shape, a path or a picture")
        }
        ToolbarItem(id: "light") {
            Menu {
                LightItems(model: model)
            } label: {
                icon("Light", Glyph.radialLight.image)
            }.help("Add a light")
        }
        ToolbarItem(id: "library") {
            Button("Library", systemImage: "books.vertical") { library.toggle() }.help("Add an object from the library")
                .popover(isPresented: $library, arrowEdge: .bottom) { ObjectLibrary(model: model) }
        }
    }
    @ToolbarContentBuilder private var changing: some CustomizableToolbarContent {
        ToolbarItem(id: "tool") {
            Picker("Tool", selection: $model.tool) {
                ForEach(Tool.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
            }.pickerStyle(.segmented).help("Move (W), rotate (E) or scale (R) with the handles")
        }
        ToolbarItem(id: "snap") {
            // the group keeps it apart from the button beside it, and gray leaves the color to Render
            ControlGroup { Toggle(isOn: $model.magnet) { icon("Magnet", Glyph.magnet.image) }.tint(.gray) }
                .help("Hold what you drag at what it touches (N). Option lets go.")
        }
    }
    @ToolbarContentBuilder private var finishing: some CustomizableToolbarContent {
        ToolbarItem(id: "history", placement: .primaryAction) {
            Button("Render History", systemImage: "photo.stack") { model.showHistory.toggle() }
                .help("Pictures you rendered before").popover(isPresented: $model.showHistory, arrowEdge: .bottom) {
                    HistoryView(model: model)
                }
        }
        ToolbarItem(id: "render", placement: .primaryAction) { RenderButton(model: model, run: model.run) }
        ToolbarItem(id: "inspector", placement: .primaryAction) {
            Button("Inspector", systemImage: "sidebar.trailing") { model.inspector.toggle() }
                .help(model.inspector ? "Hide the inspector" : "Show the inspector")
        }
    }
    private func icon(_ t: String, _ i: Image) -> some View {
        Label {
            Text(t)
        } icon: {
            i
        }
    }
}

/// Starts the final picture, and stops it while it runs.
struct RenderButton: View {
    let model: Model; @ObservedObject var run: RenderRun
    var body: some View {
        Button(run.running ? "Stop" : "Render", systemImage: run.running ? "stop.fill" : "camera.aperture") {
            if run.running { run.stop() } else { model.render() }
        }.labelStyle(.titleAndIcon).buttonStyle(.borderedProminent)
            .help(run.running ? "Stop and keep what is done (⌘.)" : "Render what the view shows (⌘R)")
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
                Circle().fill(alt >= 0 ? Color.sunlight : .white).frame(width: Space.l, height: Space.l).position(
                    x: r + sin(a) * k, y: r - cos(a) * k)
            }.contentShape(Circle()).gesture(
                DragGesture(minimumDistance: 0).onChanged { d in
                    let x = d.location.x - r, y = r - d.location.y; az = Float(atan2(x, y)) / deg;
                    let e = Float(1 - min(1, hypot(x, y) / r)) * 90;
                    alt = NSEvent.modifierFlags.contains(.option) ? -e : e
                })
        }.help("Drag to move the sun. Hold Option for night.").accessibilityLabel("Sun direction").accessibilityValue(
            "\(az.formatted(.number.precision(.fractionLength(0)))) degrees, height \(alt.formatted(.number.precision(.fractionLength(0))))"
        )
    }
}

// MARK: sidebar
/// An object and the ones it holds.
private struct Branch: View {
    @ObservedObject var model: Model; let o: Object, kids: [UUID?: [Object]]; @Binding var closed: Set<UUID>
    var body: some View {
        if let inside = kids[o.id] {
            DisclosureGroup(
                isExpanded: Binding {
                    !closed.contains(o.id)
                } set: { open in
                    if open { closed.remove(o.id) } else { closed.insert(o.id) }
                }
            ) {
                ForEach(inside) { Branch(model: model, o: $0, kids: kids, closed: $closed) }
            } label: {
                ObjectRow(model: model, o: o)
            }.tag(o.id)
        } else {
            ObjectRow(model: model, o: o).tag(o.id)
        }
    }
}
struct Sidebar: View {
    @ObservedObject var model: Model; @State private var search = ""; @State private var closed = Set<UUID>()
    private var nano: Scene { var s = model.shown; s.timeline = Timeline(); return s }
    var body: some View {
        let all = model.shown.objects, ids = Set(all.map(\.id)),
            kids = Dictionary(grouping: all) { $0.parent.flatMap { ids.contains($0) ? $0 : nil } }
        ;
        List(selection: $model.selection) {
            if search.isEmpty {
                ForEach(kids[nil] ?? []) { Branch(model: model, o: $0, kids: kids, closed: $closed) }
            } else {
                ForEach(all.filter { $0.name.localizedCaseInsensitiveContains(search) }) {
                    ObjectRow(model: model, o: $0).tag($0.id)
                }
            }
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Filter")
        .contextMenu(forSelectionType: UUID.self) { ids in
            if !ids.isEmpty {
                item("Frame", ids) { model.frame() }; Divider();
                item("Duplicate", ids) { model.duplicate(Xform(scale: V3(1, 1, 1)), times: 1) };
                item("Group", ids) { model.group() }; item("Ungroup", ids) { model.ungroup() };
                item("Lock or Unlock", ids) { model.lock() }; Divider(); item("Delete", ids) { model.delete() }
            }
        } primaryAction: { ids in
            pick(ids); model.frame()
        }
        .onDeleteCommand { model.delete() }
        .safeAreaInset(edge: .bottom) {
            if model.livePreview && model.viewKind != .camera {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Camera").font(.small).foregroundStyle(.secondary);
                    LivePreview(scene: nano, samples: 3).aspectRatio(
                        CGFloat(model.scene.render.width) / CGFloat(max(1, model.scene.render.height)),
                        contentMode: .fit)
                }.padding(Space.m)
            }
        }
    }
    /// The menu can open on rows that are not selected, and then it acts on those.
    private func pick(_ ids: Set<UUID>) { if !ids.isSubset(of: model.selection) { model.selection = ids } }
    private func item(_ t: String, _ ids: Set<UUID>, _ act: @escaping () -> Void) -> some View {
        Button(t) {
            pick(ids); act()
        }
    }
}
/// An object in the list. The eye shows under the pointer, and always on a hidden object.
struct ObjectRow: View {
    @ObservedObject var model: Model; let o: Object; @State private var hover = false
    var body: some View {
        Label {
            HStack(spacing: Space.s) {
                Text(o.name).lineLimit(1).foregroundStyle(o.hidden ? .secondary : .primary);
                if o.boolean != .neutral {
                    Text(["", "+", "−", "∩"][o.boolean.rawValue]).foregroundStyle(.secondary).help(o.boolean.label)
                }; Spacer(minLength: 0);
                if o.locked {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary).imageScale(.small)
                        .accessibilityLabel("Locked")
                }
                Button(o.hidden ? "Show \(o.name)" : "Hide \(o.name)", systemImage: o.hidden ? "eye.slash" : "eye") {
                    model.edit("Show or Hide") { $0[o.id]?.hidden.toggle() }
                }.labelStyle(.iconOnly).buttonStyle(.borderless).opacity(hover || o.hidden ? 1 : 0)
            }
        } icon: {
            if o.family == 0 {
                o.glyph.image
            } else {
                o.glyph.image.foregroundStyle(familyColors[max(0, min(8, o.family))].color)
            }
        }.contentShape(Rectangle()).onHover { hover = $0 }
    }
}

// MARK: inspectors
enum Tab: String, CaseIterable { case object = "Object", material = "Material", sky = "Sky", scene = "Scene" }
struct Inspector: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $model.tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).wide().labelsHidden().padding([.top, .horizontal], Space.m)
            if model.tab == .object, model.primary == nil {
                ContentUnavailableView(
                    "Nothing Selected", systemImage: "cursorarrow.click",
                    description: Text("Click an object in the scene or in the list.")
                ).frame(maxHeight: .infinity)
            } else {
                Fields(.inspector) {
                    switch model.tab {
                    case .object: ObjectPanel(model: model);
                    case .material: MaterialPanel(model: model);
                    case .sky: SkyPanel(model: model);
                    case .scene: ScenePanel(model: model)
                    }
                }
            }
        }
    }
}
struct ObjectPanel: View {
    @ObservedObject var model: Model
    var body: some View {
        if let o = model.primary {
            Group {
                Section {
                    TextField("Name", text: model.bind(o.id, \.name, "Rename", or: "", all: false));
                    Row("Combine") {
                        Picker("Combine", selection: model.bind(o.id, \.boolean, "Combine", or: .neutral)) {
                            ForEach(BooleanOp.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden().help("How it combines with the other objects of its group")
                    }
                    if o.boolean == .negative {
                        Toggle(
                            "Cut surfaces keep this material",
                            isOn: model.bind(o.id, \.transferMaterial, "Transfer Material", or: false))
                    }
                } footer: {
                    if model.selection.count > 1 {
                        Text("\(model.selection.count) objects selected. Shared settings change on all of them.")
                    } else if o.boolean != .neutral, o.parent == nil {
                        Text("Group it with other objects to see them combine.")
                    }
                }
                Section2("Place and Size") {
                    Vec("Position", x(o, \.xf.pos, V3())); Vec("Rotation", x(o, \.xf.rot, V3()));
                    Vec("Size", x(o, \.xf.scale, V3(1, 1, 1)))
                    Group {
                        Menu("Align") { AlignItems(model: model) }; Menu("Flip") { FlipItems(model: model) };
                        Menu("Reset") { ResetItems(model: model) }
                    }.asButtons()
                }
                kindSection(o)
                Section {
                    links(o); display(o); animation(o)
                }
            }
        }
    }
    private func links(_ o: Object) -> some View {
        Fold("Links", open: false) {
            ObjectMenu(model: model, label: "Parent", id: o.parent, not: o.id) { p in
                model.edit("Link") { $0.reparent(o.id, to: p) }
            }
            if o.parent != nil {
                Row("Follow its") {
                    HStack(spacing: Space.s) {
                        Toggle("Move", isOn: model.bind(o.id, \.inheritMove, "Link", or: true));
                        Toggle("Rotate", isOn: model.bind(o.id, \.inheritRotate, "Link", or: true));
                        Toggle("Size", isOn: model.bind(o.id, \.inheritScale, "Link", or: true))
                    }.toggleStyle(.checkbox).fixedSize()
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
    }
    private func display(_ o: Object) -> some View {
        Fold("Display", open: false) {
            Row("Family") {
                Picker("Family", selection: model.bind(o.id, \.family, "Family", or: 0)) {
                    ForEach(model.scene.families.indices, id: \.self) { Text(model.scene.families[$0]).tag($0) }
                }.labelsHidden()
            }; Toggle("Locked", isOn: model.bind(o.id, \.locked, "Lock", or: false));
            Toggle("Hidden", isOn: model.bind(o.id, \.hidden, "Hide", or: false));
            Toggle("Show as box", isOn: model.bind(o.id, \.showBox, "Show as Box", or: false));
            TextField(
                "Web link", text: model.bind(o.id, \.url, "Web Link", or: ""), prompt: Text("https://…")
            ).help("Used by the HTML image map")
        }
    }
    private func animation(_ o: Object) -> some View {
        Fold("Animation", open: false) {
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
                Button("Edit Terrain") { model.open(.terrain) }
                LabeledContent("Resolution", value: "\(o.terrain?.n ?? 0) × \(o.terrain?.n ?? 0)")
            }
        case .mesh:
            Section2("Mesh") {
                Button("Edit Mesh") { model.open(.mesh) };
                if let m = o.mesh.flatMap({ model.scene.meshes[$0] }) {
                    LabeledContent("Triangles", value: (m.triangles.count / 3).formatted())
                }
            }
        case .path:
            Section2("Path") {
                Toggle("Closed", isOn: model.bind(o.id, \.closed, "Close Path", or: false));
                HStack(spacing: Space.s) {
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
                }; Text("Drag the white points in the view.").font(.small).foregroundStyle(.secondary)
            }
        case .light:
            if let l = o.light {
                Section2("Light") {
                    Row("Kind") {
                        Picker("Kind", selection: g(o, \.kind, .radial)) {
                            ForEach(LightKind.allCases) { Text($0.label).tag($0) }
                        }.labelsHidden()
                    }; Tint("Color", g(o, \.v.color, V3(1, 1, 1))); Num("Brightness", g(o, \.v.intensity, 1), -4...10);
                    Num("Softness", g(o, \.v.softness, 0));
                    Choice("Falloff", g(o, \.falloff, 2), ["None", "Linear", "Squared", "Ranged"]);
                    Num("Range", g(o, \.v.range, 40), 1...500); Num("Visible beam", g(o, \.v.visible, 0));
                    Toggle("Cast shadows", isOn: g(o, \.castShadows, true));
                    if l.v.visible > 0 { Toggle("Shadows inside beam", isOn: g(o, \.volumeShadows, false)) }
                    Row("Gel") {
                        HStack(spacing: Space.s) {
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
        Group {
            if let o = model.primary {
                Section {
                    HStack(spacing: Space.m) {
                        Thumb(Thumbs.key(o.material), Size.bigTile) { [m = o.material, p = model.scene.pictures] in
                            Stage.material(m, p)
                        };
                        VStack(alignment: .leading, spacing: Space.s) {
                            TextField("Name", text: model.bind(o.id, \.material.name, "Rename Material", or: ""))
                                .labelsHidden();
                            HStack(spacing: Space.s) {
                                Button("Edit Material") { model.open(.material) };
                                Button("Add to Library") { mine.add(o.material.name, o.material) }
                            }
                        }
                    }
                }
                Section2("Quick Settings") {
                    Tint("Color", model.bind(o.id, \.material.v.diffuseColor, "Material Color", or: V3()));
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
                Section { Text("Select an object, then click a material.").foregroundStyle(.secondary) }
            }
            Section {
                ForEach(mine.groups, id: \.self) { g in
                    Fold(g) { grid(mine.items.filter { $0.group == g }.map { ($0.value, $0.id) }) }
                };
                ForEach(Presets.materials) { g in
                    Fold(g.name, open: g.id == Presets.materials[0].id) { grid(g.items.map { ($0, nil) }) }
                }
            } footer: {
                Problem(mine: mine)
            }
        }
    }
    func grid(_ l: [(Material, UUID?)]) -> some View {
        LazyVGrid(columns: Tile.columns(Size.tile), spacing: Space.l) {
            ForEach(l.indices, id: \.self) { i in
                let m = l[i].0;
                Button {
                    model.setMaterial(m)
                } label: {
                    Tile(m.name, Thumbs.key(m), chosen: model.primary?.material == m) { Stage.material(m) }
                }.buttonStyle(.plain).disabled(model.selection.isEmpty).help(m.name).contextMenu {
                    if let id = l[i].1 { Button("Delete", role: .destructive) { mine.delete(id) } }
                }
            }
        }.padding(.vertical, Space.xs)
    }
}
struct SkyPanel: View {
    @ObservedObject var model: Model; @ObservedObject private var mine = Libraries.skies
    var body: some View {
        Group {
            Section {
                TextField("Name", text: model.bind(\.sky.name, "Sky Name"))
                HStack(spacing: Space.s) {
                    Button("Randomize", systemImage: "dice") {
                        model.edit("Randomize Sky") { SkyTools.randomize(&$0.sky) }
                    }
                    Button("Add to Library") { mine.add(model.shown.sky.name, model.shown.sky) }
                }
            }
            Section {
                Fold("Library") {
                    if !mine.items.isEmpty { grid(mine.items.map { ($0.value, $0.id) }) }
                    grid(Presets.skies.map { ($0, nil) })
                }
            } footer: {
                Problem(mine: mine)
            }
            Section {
                Fold("Sun", open: false) { SkyTools.sun(model) }
                Fold("Atmosphere", open: false) { SkyTools.air(model) }
                Fold("Clouds", open: false) { SkyTools.clouds(model) }
                Fold("Moon and Stars", open: false) { SkyTools.night(model) }
            }
        }
    }
    func grid(_ l: [(Sky, UUID?)]) -> some View {
        LazyVGrid(columns: Tile.columns(Size.bigTile), spacing: Space.l) {
            ForEach(l.indices, id: \.self) { i in
                let k = l[i].0;
                Button {
                    model.edit("Choose Sky") { $0.sky = k }
                } label: {
                    Tile(k.name, "s" + Thumbs.key(k), Size.bigTile, chosen: model.shown.sky == k) { Stage.sky(k) }
                }.buttonStyle(.plain).contextMenu {
                    if let id = l[i].1 { Button("Delete", role: .destructive) { mine.delete(id) } }
                }
            }
        }.padding(.vertical, Space.xs)
    }
}
/// What went wrong with the file of a library.
struct Problem<T: Codable>: View {
    @ObservedObject var mine: Library<T>
    var body: some View { if let e = mine.error { Text(e).foregroundStyle(Color.danger) } }
}
struct ScenePanel: View {
    @ObservedObject var model: Model
    var body: some View {
        Group {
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
                        "Travel along it during the animation",
                        isOn: Binding {
                            model.scene.camera.travel
                        } set: { v in
                            model.edit("Camera Path") { $0.camera.travel = v }
                        })
                }
            }
            Section2("Picture") {
                Row("Size") {
                    HStack(spacing: Space.xs) {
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
                    }.labelsHidden()
                }
                Row("Smoothing") {
                    Picker("Smoothing", selection: model.bind(\.render.samples, "Smoothing")) {
                        ForEach([1, 4, 16, 36, 64, 144, 256], id: \.self) {
                            Text($0 == 1 ? "Off" : "\($0) rays per pixel").tag($0)
                        }
                    }.labelsHidden()
                }
                Count("Reflection depth", model.bind(\.render.maxDepth, "Depth"), 0...12);
                Toggle("Textures", isOn: model.bind(\.render.textures, "Textures"));
                Toggle("Shadows", isOn: model.bind(\.render.shadows, "Shadows"));
                Toggle("Gamma correction", isOn: model.bind(\.render.gamma, "Gamma"));
                Toggle("Dither", isOn: model.bind(\.render.dither, "Dither"))
            }
            Section {
                Fold("Families", open: false) {
                    ForEach(model.scene.families.indices, id: \.self) { i in
                        HStack(spacing: Space.s) {
                            Circle().fill(familyColors[min(8, i)].color).frame(width: Space.m, height: Space.m);
                            TextField("Family", text: model.bind(\.families[i], "Rename Family")).labelsHidden()
                            Button("Select") { model.select { $0.family == i } }
                        }
                    }
                }
                Fold("Contents", open: false) {
                    contents
                    Button("Picture Library") { model.open(.pictures) }
                }
            }
        }
    }
    @ViewBuilder private var contents: some View {
        let s = model.shown, kinds = Dictionary(grouping: s.objects, by: \.kind).mapValues(\.count),
            triangles = s.objects.compactMap { $0.mesh.flatMap { s.meshes[$0] } }.reduce(0) {
                $0 + $1.triangles.count / 3
            }
        LabeledContent("Objects", value: s.objects.count.formatted())
        ForEach(Kind.allCases.filter { kinds[$0] != nil }) {
            LabeledContent($0.rawValue.capitalized, value: kinds[$0]!.formatted())
        }
        LabeledContent("Mesh triangles", value: triangles.formatted())
        LabeledContent(
            "Terrain heights", value: s.objects.compactMap(\.terrain).reduce(0) { $0 + $1.h.count }.formatted())
        LabeledContent("Pictures", value: s.pictures.count.formatted())
        LabeledContent("Animation tracks", value: s.timeline.tracks.count.formatted())
        LabeledContent("Animation keys", value: s.timeline.tracks.reduce(0) { $0 + $1.keys.times.count }.formatted())
    }
}

// MARK: libraries
struct ObjectLibrary: View {
    @ObservedObject var model: Model; @ObservedObject private var mine = Libraries.objects
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if !mine.items.isEmpty {
                    ForEach(mine.groups, id: \.self) { g in
                        Text(g).font(.heading);
                        LazyVGrid(columns: Tile.columns(Size.bigTile), spacing: Space.l) {
                            ForEach(mine.items.filter { $0.group == g }) { i in
                                cell(i.name, "o\(i.id)") { i.value }.contextMenu {
                                    Button("Delete", role: .destructive) { mine.delete(i.id) }
                                }
                            }
                        }
                    }
                }
                ForEach(Presets.objects) { g in
                    Text(g.name).font(.heading);
                    LazyVGrid(columns: Tile.columns(Size.bigTile), spacing: Space.l) {
                        ForEach(g.items.indices, id: \.self) { i in
                            let it = g.items[i]; cell(it.name, "p\(it.name)") { it.make(1) }
                        }
                    }
                }
                Button("Add Selection") {
                    model.copy();
                    if let d = NSPasteboard.general.data(forType: Model.clip), let s = try? Scene.load(d) {
                        mine.add(model.primary?.name ?? "Object", s)
                    }
                }.disabled(model.selection.isEmpty)
                Problem(mine: mine)
            }.padding(Space.l)
        }.frame(width: Size.sheet, height: Size.sheet)
    }
    func cell(_ n: String, _ key: String, _ s: @escaping () -> Scene) -> some View {
        Button {
            if let g = Presets.objects.flatMap(\.items).first(where: { "p\($0.name)" == key }) {
                model.insert(g.make(.random(in: 1...9999)), n)
            } else {
                model.insert(s(), n)
            }
        } label: {
            Tile(n, key, Size.bigTile) { Stage.object(s()) }
        }.buttonStyle(.plain).help("Add \(n)")
    }
}
// MARK: timeline strip
struct TransportBar: View {
    @ObservedObject var model: Model; var shortcut = true
    @State private var hold = TimeMagnet()
    var keys: [Double] {
        Array(
            Set(
                model.scene.timeline.tracks.filter {
                    model.selection.isEmpty || $0.object.map(model.selection.contains) ?? false
                }.flatMap { $0.keys.times })
        ).sorted()
    }
    var body: some View {
        // the least used parts go first when there is little room
        ViewThatFits(in: .horizontal) {
            bar(2); bar(1); bar(0)
        }.padding(.horizontal, Space.l).frame(height: Size.bar)
    }
    private func bar(_ room: Int) -> some View {
        HStack(spacing: Space.m) {
            IconButton(model.playing ? "Pause" : "Play", model.playing ? "pause.fill" : "play.fill") { model.play() }
            HStack(spacing: 0) {
                IconButton("Previous Key", "chevron.left") { model.setTime(keys.last { $0 < model.time - 1e-4 } ?? 0) }
                IconButton("Add Key", "diamond.fill") { model.addKey() }.foregroundStyle(Color.keyframe).help(
                    "Remember the selection here, or the camera and sky when nothing is selected (⌥⌘K)")
                IconButton("Next Key", "chevron.right") {
                    model.setTime(keys.first { $0 > model.time + 1e-4 } ?? model.scene.timeline.duration)
                }
            }
            Text(String(format: "%.2f", model.time)).monospacedDigit().fixedSize()
                .frame(minWidth: 40, alignment: .trailing).accessibilityLabel("Current time")
            track.frame(minWidth: room > 0 ? 160 : 64)
            HStack(spacing: Space.xs) {
                TextField(
                    "Length",
                    value: Binding {
                        model.scene.timeline.duration
                    } set: { v in
                        model.edit("Length") { $0.timeline.duration = max(0.1, min(3600, v)) }
                    }, format: .number.precision(.fractionLength(0...2))
                ).frame(width: Size.axis).textFieldStyle(.roundedBorder).labelsHidden().help("Length of the animation")
                    .accessibilityLabel("Length in seconds")
                Text("s").foregroundStyle(.secondary)
            }
            if room > 0 {
                Toggle("Auto Key", isOn: $model.autoKey).toggleStyle(.checkbox).fixedSize()
                    .help("Add a key after every change")
            }
            if shortcut, room > 1 { Button("Motion Editor") { model.open(.motion) } }
        }
    }
    private var track: some View {
        GeometryReader { g in
            let d = max(0.01, model.scene.timeline.duration);
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary).frame(height: Space.xs);
                ForEach(keys, id: \.self) { k in
                    Rectangle().fill(Color.keyframe).frame(width: Size.mark, height: Size.mark)
                        .rotationEffect(.degrees(45)).position(x: g.size.width * k / d, y: g.size.height / 2)
                };
                Capsule().fill(hold.holds ? Color.guide : .accentColor).frame(width: Space.xs, height: Space.l)
                    .position(x: g.size.width * min(1, model.time / d), y: g.size.height / 2)
            }.contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 0).onChanged {
                    model.setTime(hold.time(at: $0.location.x, g.size.width, d, [0, d] + keys, on: model.magnet))
                }.onEnded { _ in hold = TimeMagnet() })
        }.frame(height: Size.control).accessibilityRepresentation {
            Slider(
                value: Binding {
                    model.time
                } set: {
                    model.setTime($0)
                }, in: 0...max(0.1, model.scene.timeline.duration)
            ) { Text("Time in seconds") }
        }
    }
}
