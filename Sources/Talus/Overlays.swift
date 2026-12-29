import SwiftUI
import TalusCore

/// A small round button with an icon, for the bars and cards around the picture.
struct IconButton: View {
    let name: String, symbol: String, on: Bool, act: () -> Void
    init(_ n: String, _ s: String, on: Bool = false, _ a: @escaping () -> Void) {
        name = n; symbol = s; self.on = on; act = a
    }
    var body: some View {
        Button(action: act) { Image(systemName: symbol) }.buttonStyle(ToolStyle(on: on, height: Size.control))
            .help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
extension View {
    /// The surface of a message or a picture over the scene.
    fileprivate func card() -> some View { glass(RoundedRectangle(cornerRadius: Radius.large, style: .continuous)) }
}

/// Work in progress and the latest message, at the top right of the picture.
struct StatusStack: View {
    @ObservedObject var model: Model; @ObservedObject private var jobs = Jobs.shared; @State private var hover = false;
    @State private var details = false
    var body: some View {
        VStack(alignment: .trailing, spacing: Space.s) {
            ForEach(jobs.list) { j in
                HStack(spacing: Space.s) {
                    ProgressView(value: min(1, max(0, j.fraction))).progressViewStyle(.circular).controlSize(.small)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(j.title).fontWeight(.medium);
                        Text([j.detail, j.left ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")).font(.small)
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    IconButton("Stop", "stop.fill", j.stop)
                }.padding(.leading, Space.m).padding([.trailing, .vertical], Space.s).card()
                    .accessibilityElement(children: .contain)
            }
            if let n = model.note { message(n).id(n.id).transition(.opacity) }
        }.frame(maxWidth: 360, alignment: .topTrailing).animation(.quick, value: model.note?.id)
            .animation(.quick, value: jobs.list.count)
    }
    @ViewBuilder func buttons(_ n: Note) -> some View {
        if let a = n.action {
            Button(a.name) {
                if model.note?.id == n.id { model.note = nil }; a.run()
            }.controlSize(.small)
        }; if n.detail != nil { Button(details ? "Less" : "Details") { details.toggle() }.controlSize(.small) }
    }
    func message(_ n: Note) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(
                    systemName: n.kind == .done
                        ? "checkmark.circle.fill"
                        : n.kind == .notice ? "info.circle.fill" : "exclamationmark.triangle.fill"
                ).foregroundStyle(n.kind == .done ? Color.done : n.kind == .notice ? .accentColor : .warning)
                    .accessibilityHidden(true)
                Text(n.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if n.text.count < 40 { buttons(n) }
                IconButton("Close", "xmark") { model.note = nil }
            }
            if n.text.count >= 40, n.action != nil || n.detail != nil {
                HStack(spacing: Space.s) { buttons(n) }.padding(.leading, Space.xl)
            }
            if details, let d = n.detail {
                Text(d).font(.small.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }.padding(.leading, Space.m).padding([.trailing, .vertical], Space.s).card().onHover { hover = $0 }
            .task(id: "\(n.id)\(hover)") {
                guard n.kind == .done, !hover else { return };
                try? await Task.sleep(for: .seconds(n.action == nil ? 2.5 : 5));
                if !Task.isCancelled, model.note?.id == n.id { model.note = nil }
            }
            .onAppear {
                details = false; AccessibilityNotification.Announcement(n.text).post()
            }
    }
}

/// The finished picture, small, at the bottom left. It stays until closed or until the next render.
struct ResultCard: View {
    @ObservedObject var model: Model; @ObservedObject var run: RenderRun; @State private var hover = false
    var body: some View {
        ZStack { if let r = run.result, !run.running { finished(r).transition(.opacity) } }
            .animation(.quick, value: run.result?.id)
    }
    func finished(_ r: RenderRun.Result) -> some View {
        let a = CGFloat(r.image.width) / CGFloat(max(1, r.image.height)), w = min(240, 180 * a), h = min(180, w / a)
        return VStack(alignment: .leading, spacing: Space.s) {
            Image(decorative: r.image, scale: 1).resizable().interpolation(.high).frame(width: w, height: h).clipShape(
                RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
            )
            .overlay(alignment: .topTrailing) {
                IconButton("Close", "xmark") { run.result = nil }.background(.regularMaterial, in: Circle())
                    .padding(Space.xs).opacity(hover ? 1 : 0)
            }
            .contentShape(Rectangle()).onTapGesture { if run.image != nil { run.showing.toggle() } }.onDrag {
                Self.provider(r)
            }.help("Drag this picture into another app. Click to see it full size.").accessibilityLabel(
                "Finished picture"
            ).accessibilityHint(r.report)
            HStack(spacing: 0) {
                if hover {
                    IconButton("Copy", "doc.on.doc") { Pictures.copy(r.image) };
                    IconButton("Save. Option-click to choose the place and format", "square.and.arrow.down") {
                        Pictures.save(r.image, r.name, ask: NSEvent.modifierFlags.contains(.option), model)
                    }; if let f = r.file { IconButton("Show in Finder", "folder") { Pictures.reveal(f) } };
                    if run.canResume { IconButton("Resume", "play.fill") { run.resume() } }; Spacer(minLength: 0)
                } else {
                    Text(
                        r.complete
                            ? r.file != nil
                                ? "Saved, \(r.image.width) × \(r.image.height)" : "\(r.image.width) × \(r.image.height)"
                            : "Pass \(r.passes) of \(r.total)"
                    ).font(.small).foregroundStyle(.secondary).lineLimit(1).padding(.leading, Space.xs)
                    Spacer(minLength: 0)
                }
            }.frame(width: max(w, 120), height: Size.control)
        }.padding(Space.s).card().onHover { hover = $0 }
            .contextMenu {
                Button("Copy") { Pictures.copy(r.image) };
                Button("Save As…") { Pictures.save(r.image, r.name, ask: true, model) };
                if let f = r.file { Button("Show in Finder") { Pictures.reveal(f) } }; Divider(); Text(r.report);
                Button("Close") { run.result = nil }
            }
            .accessibilityElement(children: .contain).accessibilityAction(named: "Copy") { Pictures.copy(r.image) }
            .accessibilityAction(named: "Save") { Pictures.save(r.image, r.name, ask: false, model) }
            .accessibilityAction(named: "Close") { run.result = nil }
    }
    static func provider(_ r: RenderRun.Result) -> NSItemProvider {
        if let f = r.file, let p = NSItemProvider(contentsOf: f) { return p };
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(r.name + ".png");
        try? Pictures.write(r.image, u); return NSItemProvider(contentsOf: u) ?? NSItemProvider()
    }
}

struct HistoryView: View {
    @ObservedObject var model: Model; @State private var files: [URL] = []
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text("Render History").font(.dialogTitle); Spacer();
                Button("Open Folder") {
                    try? FileManager.default.createDirectory(at: Prefs.pictures, withIntermediateDirectories: true);
                    NSWorkspace.shared.open(Prefs.pictures)
                }.controlSize(.small)
            }
            if files.isEmpty {
                ContentUnavailableView(
                    "No Pictures Yet", systemImage: "photo.stack",
                    description: Text(
                        Prefs.d.bool(forKey: "autosave")
                            ? "Finished renders appear here."
                            : "Turn on automatic saving in Render Options to keep finished renders here."))
            } else {
                ScrollView {
                    LazyVGrid(columns: Tile.columns(144), spacing: Space.l) {
                        ForEach(files, id: \.self) { HistoryCell(model: model, file: $0, removed: load) }
                    }
                }
            }
        }.padding(Space.l).frame(width: Size.sheet, height: 400).onAppear(perform: load).onChange(
            of: model.historyChanged
        ) {
            load()
        }
    }
    func load() { files = Array(Pictures.newest(Prefs.pictures, "png").prefix(50)) }
}
struct HistoryCell: View {
    @ObservedObject var model: Model; let file: URL, removed: () -> Void; @State private var image: CGImage?;
    @State private var hover = false
    var scene: URL? {
        let u = Pictures.scene(for: file); return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }
    var body: some View {
        VStack(spacing: Space.s) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.medium, style: .continuous).fill(.quaternary);
                if let i = image {
                    Image(decorative: i, scale: 2).resizable().aspectRatio(contentMode: .fit).clipShape(
                        RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                    ).padding(Space.xs)
                }
            }.frame(height: 96)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 0) {
                        IconButton("Copy", "doc.on.doc", copy);
                        IconButton("Show in Finder", "folder") { Pictures.reveal(file) };
                        if scene != nil { IconButton("Restore This Scene", "arrow.uturn.backward", restore) }
                    }.glass(Capsule()).padding(Space.s).opacity(hover ? 1 : 0)
                }
                .contentShape(Rectangle()).onTapGesture(count: 2) { NSWorkspace.shared.open(file) }.onDrag {
                    NSItemProvider(contentsOf: file) ?? NSItemProvider()
                }.onHover { hover = $0 }
            Text(file.deletingPathExtension().lastPathComponent).font(.small).foregroundStyle(.secondary).lineLimit(1)
                .truncationMode(.middle).help(file.lastPathComponent)
        }.contextMenu {
            Button("Open") { NSWorkspace.shared.open(file) }; Button("Copy", action: copy);
            Button("Show in Finder") { Pictures.reveal(file) };
            Button("Restore This Scene", action: restore).disabled(scene == nil); Divider();
            Button("Move to Trash", role: .destructive) {
                NSWorkspace.shared.recycle([file]) { _, _ in DispatchQueue.main.async(execute: removed) }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(file.deletingPathExtension().lastPathComponent)
        .task(id: file) {
            let f = file; image = await Task.detached { Pictures.small(f, 320) }.value
        }
    }
    func copy() {
        if let d = try? Data(contentsOf: file), let i = decodeImage(d) { Pictures.copy(i) }
    }
    func restore() {
        guard let u = scene else { return };
        do {
            model.replace(try Scene.load(Data(contentsOf: u)), "Restore Scene"); model.showHistory = false;
            model.note = Note("Scene restored. Undo brings back the one you had.")
        } catch { model.note = Note(error) }
    }
}

struct FingerOptions: View {
    @AppStorage("fingersPan") private var pan = false
    var body: some View {
        Picker("Two-finger drag", selection: $pan) {
            Text("Orbit (Shift to Pan)").tag(false); Text("Pan (Shift to Orbit)").tag(true)
        }
    }
}
struct SavingOptions: View {
    @AppStorage("autosave") private var autosave = true; @AppStorage("picturesFolder") private var folder = ""
    var body: some View {
        Toggle("Save automatically", isOn: $autosave)
        LabeledContent("Save to") {
            Text((Prefs.pictures.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
            Button("Choose…") { if let u = Panels.folder("Save Pictures Here") { folder = u.path } }
        }.disabled(!autosave).id(folder)
    }
}
struct RenderOptionsSheet: View {
    @ObservedObject var model: Model; @AppStorage("renderMode") private var mode = 0;
    @AppStorage("renderScale") private var scale = 1.0; @AppStorage("panorama") private var panorama = false
    var body: some View {
        SheetFrame(
            title: "Render Options", confirm: model.region == nil || panorama ? "Render" : "Render Area",
            cancel: { model.sheet = nil },
            done: {
                model.sheet = nil; model.render()
            }
        ) {
            Fields(.sheet) {
                Picker("Show", selection: $mode) {
                    ForEach(RenderMode.allCases.filter { $0 != .objectID }) { Text($0.label).tag(Int($0.rawValue)) }
                }
                Picker("Size", selection: $scale) {
                    ForEach([0.25, 0.5, 1, 2, 4], id: \.self) {
                        let s = model.pictureSize($0, panorama); Text(verbatim: "\(s.0) × \(s.1)").tag($0)
                    }
                }
                Picker("Smoothing", selection: model.bind(\.render.samples, "Smoothing")) {
                    ForEach([1, 4, 16, 36, 64, 144, 256], id: \.self) {
                        Text($0 == 1 ? "Off" : "\($0) rays per pixel").tag($0)
                    }
                }; Toggle("360° panorama", isOn: $panorama)
                Section("Finished Pictures") { SavingOptions() }
            }.scrollDisabled(true)
        }
    }
}

/// The keys and gestures of the picture, in a window of its own.
struct KeyGuide: View {
    static let groups: [(name: String, keys: [(does: String, key: String)])] = [
        (
            "Moving Around",
            [
                ("Orbit around what is under the pointer", "Right-drag, or two fingers"),
                ("Pan", "⇧ with either, or middle-drag"), ("Move closer", "Wheel, or pinch"),
                ("Look around", "⌥ right-drag"),
                ("Walk, go down or up, faster with ⇧", "Right button and W A S D, Q E"),
                ("Frame the selection, or everything", "F, ⇧F"),
                ("Frame the object, then go back", "Double-tap with two fingers"),
                ("Previous or next view", "⌘[  ⌘]"), ("Go to a saved view, or save it", "⌥1 to ⌥4, with ⇧ to save"),
                ("See through the camera, or put it here", "⌘1, ⌥⌘0"),
            ]
        ),
        (
            "Objects",
            [
                ("Move, rotate or scale", "W  E  R"), ("Select what is behind", "Click again"),
                ("Let go of what holds it", "⌥ while dragging"), ("Magnet on or off", "N"),
                ("Next object", "Tab"), ("Nudge, ten times farther with ⇧", "Arrows, Page Up, Page Down"),
                ("Drop to the ground", "End"), ("Deselect, or close what is open", "Esc"),
            ]
        ),
        (
            "Picture",
            [
                ("Render, or stop", "⌘R, ⌘."), ("Draw the area to render", "C"), ("Render history", "⌘Y"),
                ("Composition grid", "G"), ("Play or pause", "Space"),
            ]
        ),
    ]
    var body: some View {
        Form {
            ForEach(Self.groups, id: \.name) { g in
                Section(g.name) { ForEach(g.keys, id: \.does) { LabeledContent($0.does, value: $0.key) } }
            }
        }.formStyle(.grouped).frame(width: 520, height: 560)
    }
}
/// A letter beside a number: drag sideways to change it, with Shift for ten times faster.
struct Scrub: View {
    let label: String; @Binding var v: Float; @State private var last: CGFloat = 0
    var body: some View {
        Text(label).font(.small).foregroundStyle(.secondary).frame(width: Space.m, height: Size.control)
            .contentShape(Rectangle()).sideways().help("Drag sideways to change").gesture(
                DragGesture(minimumDistance: 1).onChanged { d in
                    v +=
                        Float(d.translation.width - last) * max(0.1, abs(v) * 0.005)
                        * (NSEvent.modifierFlags.contains(.shift) ? 10 : 1);
                    last = d.translation.width
                }.onEnded { _ in last = 0 }
            ).accessibilityHidden(true)
    }
}
extension View {
    /// The pointer of something that people drag sideways.
    @ViewBuilder fileprivate func sideways() -> some View {
        if #available(macOS 15, *) {
            pointerStyle(.columnResize)
        } else {
            onHover { ($0 ? NSCursor.resizeLeftRight : .arrow).set() }
        }
    }
}
