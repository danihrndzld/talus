import SwiftUI
import TalusCore

/// The editors that stay open beside the scene.
enum Editor: String, CaseIterable {
    case terrain = "Terrain Editor", material = "Material Editor", mesh = "Mesh Editor", motion = "Motion Editor",
        pictures = "Picture Library"
    var size: NSSize {
        switch self {
        case .terrain: NSSize(width: 1200, height: 720)
        case .material: NSSize(width: 960, height: 680)
        case .motion: NSSize(width: 1000, height: 664)
        case .mesh: NSSize(width: 760, height: 480)
        case .pictures: NSSize(width: 600, height: 424)
        }
    }
}
/// The questions and tasks that cover the window until they are answered.
enum Sheet: String, CaseIterable, Identifiable {
    case options, movie, replicate, randomize
    var id: String { rawValue }
}

/// The window of an editor. It is a panel, so the window of the scene stays the main one and keeps getting the commands of the menu bar.
final class EditorWindow: NSPanel, NSWindowDelegate {
    private weak var model: Model?
    private let closed: () -> Void
    init(_ e: Editor, _ m: Model, closed: @escaping () -> Void) {
        model = m
        self.closed = closed
        super.init(
            contentRect: NSRect(origin: .zero, size: e.size), styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false)
        let host = NSHostingController(rootView: EditorView(editor: e, model: m))
        host.sizingOptions = .minSize
        host.sceneBridgingOptions = .title
        contentViewController = host
        title = e.rawValue
        delegate = self
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        setContentSize(e.size)
        if let w = NSApp.mainWindow?.frame {
            setFrameOrigin(NSPoint(x: w.midX - frame.width / 2, y: w.midY - frame.height / 2))
        } else {
            center()
        }
        setFrameUsingName(e.rawValue)
        setFrameAutosaveName(e.rawValue)
    }
    /// The edits belong to the scene, and so does their undo.
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { model?.undo }
    func windowWillClose(_ n: Notification) { closed() }
}
extension Model {
    func open(_ e: Editor) {
        let w = editors[e] ?? EditorWindow(e, self) { [weak self] in self?.editors[e] = nil }
        editors[e] = w
        w.makeKeyAndOrderFront(nil)
        // no field takes the keys until people click it
        w.makeFirstResponder(nil)
    }
    func closeEditors() { for w in editors.values { w.close() } }
    /// Opens the editor of what the object is made of.
    func editShape() {
        switch primary?.kind {
        case .terrain: open(.terrain)
        case .mesh: open(.mesh)
        default: break
        }
    }
    func showSky() {
        tab = .sky
        inspector = true
    }
}
private struct EditorView: View {
    let editor: Editor
    @ObservedObject var model: Model
    var body: some View {
        let o = model.primary
        Group {
            switch editor {
            case .terrain:
                if let o, let t = o.terrain {
                    TerrainEditor(model: model, id: o.id, t: t).id(o.id).navigationSubtitle(o.name)
                } else {
                    nothing("No Terrain Selected", "mountain.2", "Select a terrain in the scene to shape it.")
                }
            case .material:
                if let o, o.kind != .light {
                    MaterialEditor(
                        model: model,
                        m: Binding {
                            model.primary?.material ?? o.material
                        } set: {
                            model.setMaterial($0, live: true)
                        }
                    ).navigationSubtitle(
                        model.selection.count > 1 ? "\(model.selection.count) objects" : o.name)
                } else {
                    nothing("No Object Selected", "circle.lefthalf.filled", "Select an object to change its material.")
                }
            case .mesh:
                if let o, let k = o.mesh, let m = model.shown.meshes[k] {
                    MeshEditor(model: model, o: o, key: k, m: m).navigationSubtitle(o.name)
                } else {
                    nothing("No Mesh Selected", "point.3.connected.trianglepath.dotted", "Select a mesh to change it.")
                }
            case .motion: MotionEditor(model: model)
            case .pictures: PictureLibrary(model: model)
            }
        }.navigationTitle(editor.rawValue)
            .frame(
                minWidth: editor.size.width * 0.8, maxWidth: .infinity, minHeight: editor.size.height * 0.8,
                maxHeight: .infinity)
    }
    private func nothing(_ t: String, _ i: String, _ d: String) -> some View {
        ContentUnavailableView(t, systemImage: i, description: Text(d))
    }
}
