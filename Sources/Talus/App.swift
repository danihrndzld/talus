import SwiftUI
import TalusCore
import simd

struct TalusApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body: some SwiftUI.Scene {
        DocumentGroup(newDocument: { Model() }) { MainView(model: $0.document) }.defaultSize(width: 1320, height: 820)
            .commands { Commands2() };
        Window("Keyboard Shortcuts", id: "keys") { KeyGuide() }.windowResizability(.contentSize).commandsRemoved();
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
                // the pictures show the window as it looks in front, although the check never takes the focus
                let yes = imp_implementationWithBlock({ _ in true } as @convention(block) (AnyObject) -> Bool)
                for n in ["hasKeyAppearance", "hasMainAppearance", "_hasActiveAppearance"] {
                    if let m = class_getInstanceMethod(NSWindow.self, Selector((n))) {
                        method_setImplementation(m, yes)
                    }
                }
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
    @FocusedObject private var model: Model?; @Environment(\.openWindow) private var openWindow
    func b(
        _ t: String, _ k: KeyEquivalent? = nil, _ mod: EventModifiers = .command, sel: Bool = false,
        _ f: @escaping (Model) -> Void
    ) -> some View {
        let v = Button(t) { if let m = model { f(m) } }.disabled(model == nil || sel && model!.selection.isEmpty);
        return Group { if let k { v.keyboardShortcut(k, modifiers: mod) } else { v } }
    }
    /// A menu whose items work on the open scene.
    func menu(_ t: String, sel: Bool = false, @ViewBuilder _ items: @escaping (Model) -> some View) -> some View {
        Menu(t) { if let m = model { items(m) } }.disabled(model == nil || sel && model!.selection.isEmpty)
    }
    /// An editing command that a text field answers first, also in panels and other windows, and then the scene.
    func edit(_ t: String, _ k: KeyEquivalent?, _ s: Selector, _ f: @escaping (Model) -> Void) -> some View {
        let v = Button(t) { if !NSApp.sendAction(s, to: nil, from: nil), let m = model { f(m) } }
        return Group { if let k { v.keyboardShortcut(k) } else { v } }
    }
    var body: some Commands {
        SidebarCommands()
        InspectorCommands()
        ToolbarCommands()
        CommandGroup(after: .importExport) {
            b("Import…", "i", [.command, .shift]) { Files.importDialog($0) };
            b("Import Terrain From Picture or Map…") { Files.importTerrain($0) };
            b("Import Presets…") { Files.importPresets($0) }; Divider();
            b("Export Objects as Mesh…") { Files.exportSelection($0, adaptive: 0) };
            b("Export Simplified Mesh…") { Files.exportSelection($0, adaptive: 0.004) };
            b("Export Web Image Map…") { Files.imageMap($0) }; Button("Render Files in a Batch…") { Batch.run(model) }
        }
        CommandGroup(replacing: .pasteboard) {
            edit("Cut", "x", #selector(NSText.cut(_:))) { m in
                m.copy(); m.delete()
            }
            edit("Copy", "c", #selector(NSText.copy(_:))) { $0.copy() };
            edit("Paste", "v", #selector(NSText.paste(_:))) { $0.paste() };
            edit("Delete", nil, #selector(NSText.delete(_:))) { $0.delete() };
            edit("Select All", "a", #selector(NSText.selectAll(_:))) { m in
                m.select { !$0.locked && $0.parent == nil }
            }; b("Deselect All", "a", [.command, .shift]) { $0.selection = [] };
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
        CommandMenu("Insert") {
            menu("Land") { LandItems(model: $0) }; menu("Shape") { ShapeItems(model: $0) };
            menu("Light") { LightItems(model: $0) }
        }
        CommandMenu("Object") {
            menu("Tool") { ToolItems(model: $0) }; menu("Snapping") { SnapItems(model: $0) }; Divider();
            b("Duplicate", "d", sel: true) { $0.duplicate(Xform(scale: V3(1, 1, 1)), times: 1) };
            b("Replicate…", "d", [.command, .shift], sel: true) { $0.lab = .replicate };
            b("Randomize…", sel: true) { $0.lab = .randomize }; Divider(); b("Group", "g", sel: true) { $0.group() };
            b("Ungroup", "g", [.command, .shift], sel: true) { $0.ungroup() }; Divider();
            menu("Align", sel: true) { AlignItems(model: $0) }; menu("Flip", sel: true) { FlipItems(model: $0) };
            menu("Reset", sel: true) { ResetItems(model: $0) };
            menu("Convert To", sel: true) { ConvertItems(model: $0) }
            b("Drop to Ground", sel: true) { $0.toGround() }; b("Drop to Land", sel: true) { $0.toLand() }; Divider();
            Group {
                b("Lock or Unlock", "l", sel: true) { $0.lock() };
                b("Hide", "h", [.command, .option, .shift], sel: true) { $0.hide() }; b("Show All") { $0.showAll() }
            }; Divider()
            Group {
                b("Edit Terrain or Mesh…", "e", sel: true) { m in
                    if m.primary?.kind == .terrain {
                        m.lab = .terrain
                    } else if m.primary?.kind == .mesh {
                        m.lab = .mesh
                    }
                }; b("Edit Material…", sel: true) { $0.lab = .material }
            }
        }
        CommandMenu("Scene") {
            b("Sky Lab…", "k") { $0.lab = .sky }; b("Motion Lab…") { $0.lab = .motion };
            b("Picture Library…") { $0.lab = .pictures }; b("Scene Report…") { $0.lab = .summary }; Divider();
            b("Add Key", "k", [.command, .option]) { $0.addKey() };
            b(model?.playing == true ? "Pause" : "Play") { $0.play() }; Divider(); b("Render", "r") { $0.render() };
            b("Render Options…", "r", [.command, .shift]) { $0.lab = .options };
            b("Stop Rendering", ".") { $0.stopWork() }; b("Draw Render Area") { $0.drawRegion() };
            b("Clear Render Area") { $0.region = nil };
            b("Copy Picture") { m in
                if let r = m.run.result {
                    Pictures.copy(r.image)
                } else {
                    m.note = Note("Render a picture first, with ⌘R.", .notice)
                }
            }; b("Render History", "y") { $0.showHistory.toggle() }; Divider();
            b("Render Animation…", "r", [.command, .option]) { $0.lab = .movie }
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(ViewKind.allCases.enumerated()), id: \.element) { i, k in
                if let m = model {
                    Toggle(
                        k.rawValue,
                        isOn: Binding {
                            m.viewKind == k
                        } set: { _ in
                            m.see(k)
                        }
                    ).keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }; Divider(); menu("Display") { DisplayItems(model: $0) }
            b("Put Camera at This View", "0", [.command, .option]) { $0.placeCamera() };
            b("Previous View", "[") { $0.back() }; b("Next View", "]") { $0.forward() };
            b("Frame Selection", sel: true) { $0.frame() }; b("Frame Everything") { $0.frame(all: true) }; Divider();
            Group {
                b(model?.solo == true ? "Show Every Object" : "Show Only Selection") { $0.solo.toggle() };
                shown("Timeline", model?.showTimeline) { $0.showTimeline.toggle() };
                shown("Composition Grid", model?.guides) { $0.guides.toggle() };
                shown("Hints", model?.hints) { $0.hints.toggle() }; Divider()
            }
        }
        CommandGroup(replacing: .help) {
            Button("Talus Help") {
                NSWorkspace.shared.open(URL(string: "https://github.com/danihrndzld/talus#get-started")!)
            }.keyboardShortcut("?"); Button("Keyboard Shortcuts") { openWindow(id: "keys") }
        }
    }
    private func shown(_ t: String, _ on: Bool?, _ f: @escaping (Model) -> Void) -> some View {
        b("\(on == true ? "Hide" : "Show") \(t)") { f($0) }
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
