import SwiftUI
import TalusCore
import simd

struct TalusApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body: some SwiftUI.Scene {
        DocumentGroup(newDocument: { Model() }) { MainView(model: $0.document) }.defaultSize(width: 1320, height: 820)
            .commands { Commands2() };
        Settings {
            VStack(alignment: .leading, spacing: 16) {
                FingerOptions(); Divider(); SavingOptions()
            }.padding(20).frame(width: 440)
        }
    }
}
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(Prefs.checking ? .accessory : .regular)
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        if !Prefs.checking { NSApp.activate() };
        if NSDocumentController.shared.documents.isEmpty
            && !CommandLine.arguments.contains(where: { $0.hasSuffix(".talus") })
        {
            NSDocumentController.shared.newDocument(nil)
        }
        #if DEBUG
            // the check runs unseen, so it never covers what the user is doing
            if Prefs.checking {
                NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: nil)
                {
                    guard let w = $0.object as? NSWindow else { return }; w.ignoresMouseEvents = true;
                    if w.frame.minX > -9000 { w.setFrameOrigin(NSPoint(x: -20000, y: 0)) }
                }
            }
            if let i = CommandLine.arguments.firstIndex(of: "--self-check"), i + 1 < CommandLine.arguments.count {
                let d = URL(fileURLWithPath: CommandLine.arguments[i + 1]); Task { await SelfCheck.run(d) }
            }
        #endif
    }
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        guard let j = Jobs.shared.list.first else { return .terminateNow }; let a = NSAlert();
        a.messageText = "Talus is still working";
        a.informativeText = "“\(j.title)” is not finished. Quitting now loses it.";
        a.addButton(withTitle: "Keep Working"); a.addButton(withTitle: "Quit Anyway");
        return a.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}
struct Commands2: Commands {
    @FocusedObject private var model: Model?
    func b(
        _ t: String, _ k: KeyEquivalent? = nil, _ mod: EventModifiers = .command, sel: Bool = false,
        _ f: @escaping (Model) -> Void
    ) -> some View {
        let v = Button(t) { if let m = model { f(m) } }.disabled(model == nil || sel && model!.selection.isEmpty);
        return Group { if let k { v.keyboardShortcut(k, modifiers: mod) } else { v } }
    }
    var body: some Commands {
        CommandGroup(after: .importExport) {
            b("Import…", "i", [.command, .shift]) { Files.importDialog($0) };
            b("Import Terrain From Picture or Map…") { Files.importTerrain($0) };
            b("Import Presets…") { Files.importPresets($0) }; Divider();
            b("Export Objects as Mesh…") { Files.exportSelection($0, adaptive: 0) };
            b("Export Simplified Mesh…") { Files.exportSelection($0, adaptive: 0.004) };
            b("Export Web Image Map…") { Files.imageMap($0) }; Button("Render Files in a Batch…") { Batch.run(model) }
        }
        CommandGroup(replacing: .pasteboard) {
            b("Cut", "x") { m in if !text(#selector(NSText.cut(_:))) { m.copy(); m.delete() } };
            b("Copy", "c") { m in if !text(#selector(NSText.copy(_:))) { m.copy() } };
            b("Paste", "v") { m in if !text(#selector(NSText.paste(_:))) { m.paste() } };
            b("Select All", "a") { m in
                if !text(#selector(NSText.selectAll(_:))) { m.select { !$0.locked && $0.parent == nil } }
            }; b("Select None", "a", [.command, .shift]) { $0.selection = [] };
            b("Invert Selection") { m in
                let old = m.selection; m.select { !old.contains($0.id) && $0.parent == nil }
            }
            Menu("Select by Kind") {
                ForEach(Kind.allCases) { k in b(k.rawValue.capitalized) { $0.select { $0.kind == k } } }
            }; Divider(); b("Paste Material", sel: true) { if let x = Model.material { $0.setMaterial(x) } };
            b("Paste Position, Rotation and Size", sel: true) { m in
                if let x = Model.xform { m.edit("Paste Transform") { s in for i in m.tops(s) { s.objects[i].xf = x } } }
            }
        }
        CommandMenu("Object") {
            b("Duplicate", "d", sel: true) { $0.duplicate(Xform(scale: V3(1, 1, 1)), times: 1) };
            b("Replicate…", "d", [.command, .option], sel: true) { $0.lab = .replicate };
            b("Randomize…", sel: true) { $0.lab = .randomize }; Divider(); b("Group", "g", sel: true) { $0.group() };
            b("Ungroup", "u", sel: true) { $0.ungroup() }; Divider(); b("Lock or Unlock", "l", sel: true) { $0.lock() };
            b("Hide", "h", [.command, .option, .shift], sel: true) { $0.hide() }; b("Show All") { $0.showAll() };
            Divider(); b("Snap to Grid", sel: true) { $0.snapGrid() }; b("Drop to Ground", sel: true) { $0.toGround() };
            b("Drop to Land", sel: true) { $0.toLand() }; b("Snap Together", sel: true) { $0.together() }; Divider();
            b("Edit Terrain or Mesh…", "e", sel: true) { m in
                if m.primary?.kind == .terrain { m.lab = .terrain } else if m.primary?.kind == .mesh { m.lab = .mesh }
            }; b("Edit Material…", "m", [.command, .option], sel: true) { $0.lab = .material }
        }
        CommandMenu("Scene") {
            b("Sky Lab…", "k") { $0.lab = .sky }; b("Motion Lab…", "t") { $0.lab = .motion };
            b("Picture Library…") { $0.lab = .pictures }; b("Scene Report…") { $0.lab = .summary }; Divider();
            b("Add Key", "k", [.command, .option]) { $0.addKey() };
            b("Play or Pause", .space, [.command, .option]) { $0.play() }; Divider(); b("Render", "r") { $0.render() };
            b("Render Options…", "r", [.command, .shift]) { $0.lab = .options };
            b("Stop Rendering", ".") { $0.stopWork() }; b("Draw Render Area") { $0.drawRegion() };
            b("Clear Render Area") { $0.region = nil };
            b("Copy Picture", "c", [.command, .shift]) { m in
                if let r = m.run.result {
                    Pictures.copy(r.image); m.note = Note("Picture copied")
                } else {
                    m.note = Note("Render a picture first, with ⌘R.")
                }
            }; b("Render History", "y") { $0.showHistory.toggle() }; Divider();
            b("Render Animation…", "r", [.command, .option]) { $0.lab = .movie }
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(ViewKind.allCases.enumerated()), id: \.element) { i, k in
                b("\(k.rawValue) View", KeyEquivalent(Character("\(i + 1)"))) { $0.see(k) }
            }; Divider(); b("Put Camera at This View", "0", [.command, .option]) { $0.placeCamera() };
            b("Previous View", "[") { $0.back() }; b("Next View", "]") { $0.forward() };
            b("Frame Selection", "f", [.command, .option]) { $0.frame() };
            b("Frame Everything") { $0.frame(all: true) };
            b("Next Display Style", "w", [.command, .option]) { m in
                let a = Display.allCases; m.display = a[(a.firstIndex(of: m.display)! + 1) % a.count]
            }; b("Show Only Selection") { $0.solo.toggle() }; b("Show or Hide Timeline") { $0.showTimeline.toggle() };
            b("Show or Hide Side Panels", "\\") { _ in Prefs.d.set(!Prefs.d.bool(forKey: "panels"), forKey: "panels") };
            b("Show or Hide Composition Grid") { $0.guides.toggle() };
            b("Show or Hide Hints") { $0.hints.toggle() }; Divider()
        }
        CommandGroup(before: .help) { b("Keys in the Picture") { $0.showKeys.toggle() } }
    }
    /// Text fields keep the standard editing commands.
    func text(_ s: Selector) -> Bool {
        NSApp.keyWindow?.firstResponder is NSText && NSApp.sendAction(s, to: nil, from: nil)
    }
}
@MainActor enum Batch {
    static func run(_ m: Model?) {
        let f = Panels.open(["talus"], many: true);
        guard !f.isEmpty, let d = Panels.folder("Save Pictures Here") else { return }; start(f, d, m)
    }
    static func start(_ f: [URL], _ d: URL, _ m: Model?) {
        let flag = Flag(),
            id = Jobs.shared.begin("Rendering \(f.count) \(f.count == 1 ? "file" : "files")") { flag.stop = true }
        Task.detached {
            var bad: [String] = [], done = 0
            for (i, u) in f.enumerated() where !flag.stop {
                do {
                    let s = try Scene.load(Data(contentsOf: u)).at(0), n = max(1, s.render.samples),
                        j = try Renderer.shared.get().job(s, width: s.render.width, height: s.render.height)
                    let im = try j.finish(n, cancelled: { flag.stop }) { k in
                        DispatchQueue.main.async {
                            Jobs.shared.update(
                                id, (Double(i) + Double(k) / Double(n)) / Double(f.count), "\(i + 1) of \(f.count)")
                        }
                    };
                    try Pictures.write(
                        im,
                        Pictures.unique(d.appendingPathComponent(u.deletingPathExtension().lastPathComponent + ".png")));
                    done += 1
                } catch is CancellationError {} catch {
                    bad.append("\(u.lastPathComponent): \(error.localizedDescription)")
                }
            }
            let b = bad, n = done;
            await MainActor.run {
                let t = "\(flag.stop ? "Stopped. " : "")\(n) of \(f.count) pictures saved in \(d.lastPathComponent)";
                Jobs.shared.end(id, news: flag.stop ? nil : t);
                let note = Note(
                    ([t] + b).joined(separator: "\n"), b.isEmpty ? .done : .error,
                    action: ("Show", { NSWorkspace.shared.open(d) }))
                if let m {
                    m.note = note
                } else {
                    let a = NSAlert(); a.messageText = "Batch finished"; a.informativeText = note.text; a.runModal()
                }
            }
        }
    }
}
