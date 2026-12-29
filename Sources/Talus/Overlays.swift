import SwiftUI
import TalusCore

struct Floating: ViewModifier {
    var radius: CGFloat = 12;
    func body(content: Content) -> some View {
        content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous)).overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.primary.opacity(0.1))
        ).shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }
}
struct IconButton: View {
    let name: String, symbol: String, act: () -> Void
    init(_ n: String, _ s: String, _ a: @escaping () -> Void) { name = n; symbol = s; act = a }
    var body: some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

/// Work in progress and the latest message, at the top right of the picture.
struct StatusStack: View {
    @ObservedObject var model: Model; @ObservedObject private var jobs = Jobs.shared; @State private var hover = false;
    @State private var details = false
    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(jobs.list) { j in
                HStack(spacing: 8) {
                    ProgressView(value: min(1, max(0, j.fraction))).progressViewStyle(.circular).controlSize(.small)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(j.title).fontWeight(.medium);
                        Text([j.detail, j.left ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")).font(.caption)
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    IconButton("Stop", "stop.fill", j.stop)
                }.padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6).modifier(Floating())
                    .accessibilityElement(children: .contain)
            }
            if let n = model.note { message(n).id(n.id).transition(.opacity) }
        }.padding(12).frame(maxWidth: 380, alignment: .topTrailing).animation(
            .easeOut(duration: 0.2), value: model.note?.id
        ).animation(.easeOut(duration: 0.2), value: jobs.list.count)
    }
    @ViewBuilder func buttons(_ n: Note) -> some View {
        if let a = n.action {
            Button(a.name) {
                if model.note?.id == n.id { model.note = nil }; a.run()
            }.controlSize(.small)
        }; if n.detail != nil { Button(details ? "Less" : "Details") { details.toggle() }.controlSize(.small) }
    }
    func message(_ n: Note) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(
                    systemName: n.kind == .done
                        ? "checkmark.circle.fill"
                        : n.kind == .notice ? "info.circle.fill" : "exclamationmark.triangle.fill"
                ).foregroundStyle(n.kind == .done ? Color.green : n.kind == .notice ? .accentColor : .orange)
                    .accessibilityHidden(true)
                Text(n.text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if n.text.count < 40 { buttons(n) }
                IconButton("Close", "xmark") { model.note = nil }
            }
            if n.text.count >= 40, n.action != nil || n.detail != nil {
                HStack { buttons(n) }.padding(.leading, 24).padding(.bottom, 2)
            }
            if details, let d = n.detail {
                Text(d).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }.padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 6).modifier(Floating()).onHover { hover = $0 }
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
        ZStack { if let r = run.result, !run.running { card(r).transition(.opacity) } }.padding(12).animation(
            .easeOut(duration: 0.2), value: run.result?.id)
    }
    func card(_ r: RenderRun.Result) -> some View {
        let a = CGFloat(r.image.width) / CGFloat(max(1, r.image.height)), w = min(240, 180 * a), h = min(180, w / a)
        return VStack(alignment: .leading, spacing: 0) {
            Image(decorative: r.image, scale: 1).resizable().interpolation(.high).frame(width: w, height: h).clipShape(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(alignment: .topTrailing) {
                IconButton("Close", "xmark") { run.result = nil }.background(.regularMaterial, in: Circle()).padding(5)
                    .opacity(hover ? 1 : 0)
            }
            .contentShape(Rectangle()).onTapGesture { if run.image != nil { run.showing.toggle() } }.onDrag {
                Self.provider(r)
            }.help("Drag this picture into another app. Click to see it full size.").accessibilityLabel(
                "Finished picture"
            ).accessibilityHint(r.report)
            HStack(spacing: 2) {
                if hover {
                    IconButton("Copy", "doc.on.doc") {
                        Pictures.copy(r.image); model.note = Note("Picture copied")
                    };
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
                    ).font(.caption).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 4); Spacer(minLength: 0)
                }
            }.frame(width: max(w, 118), height: 26)
        }.padding(6).modifier(Floating()).onHover { hover = $0 }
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
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Render History").font(.headline); Spacer();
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
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(files, id: \.self) { HistoryCell(model: model, file: $0, removed: load) }
                    }
                }
            }
        }.padding(14).frame(width: 520, height: 400).onAppear(perform: load).onChange(of: model.historyChanged) {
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
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 7).fill(.quaternary);
                if let i = image {
                    Image(decorative: i, scale: 2).resizable().aspectRatio(contentMode: .fit).clipShape(
                        RoundedRectangle(cornerRadius: 5)
                    ).padding(3)
                }
            }.frame(height: 96)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 0) {
                        IconButton("Copy", "doc.on.doc", copy);
                        IconButton("Show in Finder", "folder") { Pictures.reveal(file) };
                        if scene != nil { IconButton("Restore This Scene", "arrow.uturn.backward", restore) }
                    }.modifier(Floating(radius: 8)).padding(5).opacity(hover ? 1 : 0)
                }
                .contentShape(Rectangle()).onTapGesture(count: 2) { NSWorkspace.shared.open(file) }.onDrag {
                    NSItemProvider(contentsOf: file) ?? NSItemProvider()
                }.onHover { hover = $0 }
            Text(file.deletingPathExtension().lastPathComponent).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
        if let d = try? Data(contentsOf: file), let i = decodeImage(d) {
            Pictures.copy(i); model.note = Note("Picture copied")
        }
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
        Picker("Two fingers on the trackpad:", selection: $pan) {
            Text("Orbit, and pan with ⇧").tag(false); Text("Pan, and orbit with ⇧").tag(true)
        }
    }
}
struct SavingOptions: View {
    @AppStorage("autosave") private var autosave = true; @AppStorage("picturesFolder") private var folder = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Save every finished picture automatically", isOn: $autosave);
            HStack {
                Text("Folder:");
                Text((Prefs.pictures.path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle);
                Spacer(); Button("Choose…") { if let u = Panels.folder("Save Pictures Here") { folder = u.path } }
            }.disabled(!autosave).id(folder)
        }
    }
}
struct RenderOptionsSheet: View {
    @ObservedObject var model: Model; @AppStorage("renderMode") private var mode = 0;
    @AppStorage("renderScale") private var scale = 1.0; @AppStorage("panorama") private var panorama = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Render Options").font(.title3.weight(.semibold))
            Form {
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
            }
            Divider(); SavingOptions()
            HStack {
                Spacer(); Button("Close") { model.lab = nil }.keyboardShortcut(.cancelAction);
                Button(model.region == nil || panorama ? "Render" : "Render Area") {
                    model.lab = nil; model.render()
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 440)
    }
}

struct KeyGuide: View {
    static let keys = [
        ("W  E  R", "Move, rotate, scale"), ("F, ⇧F", "Frame the selection, or everything"), ("G", "Composition grid"),
        ("C", "Draw the area to render"), ("Arrows, Page Up, Page Down", "Nudge, with Shift ×10"),
        ("End", "Drop to the ground"), ("Tab", "Next object"), ("Space", "Play or pause"),
        ("⌥1 to ⌥4", "Go to a saved view"),
        ("⌥⇧1 to ⌥⇧4", "Save the view"), ("Right-drag, two fingers", "Orbit around what is under the pointer"),
        ("⇧ with either, middle-drag", "Pan"), ("⌥ right-drag", "Look around"),
        ("Right button and W A S D, Q, E", "Walk, go down, go up, with ⇧ ×4"), ("Click again", "Select what is behind"),
        ("Wheel, pinch", "Move closer"),
        ("Double-tap with two fingers", "Frame the object, then go back"), ("⌘[, ⌘]", "Previous, next view"),
        ("⌘1, ⌥⌘0", "See through the camera, put it here"),
        ("⌘R, ⌘.", "Render, stop"), ("⌘Y", "Render history"), ("⌘\\", "Hide the side panels"),
        ("Esc", "Close or deselect"),
    ]
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Keys").font(.headline); Spacer(); IconButton("Close", "xmark", close)
            };
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                ForEach(Self.keys, id: \.0) { k, t in
                    GridRow {
                        Text(k).fontWeight(.medium).foregroundStyle(.secondary); Text(t)
                    }
                }
            }
        }.padding(16).fixedSize().modifier(Floating(radius: 16))
    }
}
/// A letter beside a number: drag sideways to change it, with Shift for ten times faster.
struct Scrub: View {
    let label: String; @Binding var v: Float; @State private var last: CGFloat = 0
    var body: some View {
        Text(label).font(.caption2).foregroundStyle(.tertiary).frame(width: 9, height: 16).contentShape(Rectangle())
            .onHover { ($0 ? NSCursor.resizeLeftRight : .arrow).set() }.help("Drag sideways to change").gesture(
                DragGesture(minimumDistance: 1).onChanged { d in
                    v +=
                        Float(d.translation.width - last) * max(0.1, abs(v) * 0.005)
                        * (NSEvent.modifierFlags.contains(.shift) ? 10 : 1);
                    last = d.translation.width
                }.onEnded { _ in last = 0 }
            ).accessibilityHidden(true)
    }
}
