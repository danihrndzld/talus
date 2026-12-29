import SwiftUI
import TalusCore
import simd

/// What a view looks at, to return to it later.
struct Place: Equatable {
    var kind: ViewKind, eye: CameraValues, centre: V3, scale: Float
}

/// Moving the view. The camera of the scene stays where it is, unless the lock is open.
extension Model {
    static let settle = 0.15, travel = 0.25

    var place: Place { Place(kind: viewKind, eye: eye, centre: orthoCentre, scale: orthoScale) }
    /// The viewpoint that navigation starts from.
    var eye: CameraValues { viewKind == .camera ? shown.camera.v : director }
    /// The highest ground or water under the eye, which navigation does not go through.
    var ground: Float {
        let y = eye.pos.y, w = shown.worlds();
        return shown.objects.filter { $0.kind == .plane && !$0.hidden }.compactMap { w[$0.id]?.point(.zero).y }
            .filter { $0 < y }.max().map { $0 + 0.5 } ?? -.infinity
    }

    /// Changes the viewpoint. In the camera view with the lock closed, the view leaves the camera and the camera stays.
    func navigate(_ f: (inout CameraValues) -> Void) {
        guard !viewKind.isOrtho else { return }
        halt(); busy()
        if viewKind == .camera && cameraFollows { edit("Move Camera", live: true) { f(&$0.camera.v) }; return }
        var v = eye; f(&v); director = v; if viewKind != .director { viewKind = .director }
    }
    /// Marks the view as moving, until just after the last step.
    private func busy() {
        if !moving { trail.leave(place); moving = true }
        rest?.invalidate();
        rest = Timer.scheduledTimer(withTimeInterval: Self.settle, repeats: false) { [weak self] _ in
            self?.moving = false
        }
    }
    func orbit(_ dx: Float, _ dy: Float, around p: V3? = nil) {
        let c = p ?? middle, y = ground; navigate { $0.orbit(yaw: dx * 0.4, pitch: -dy * 0.4, around: c, floor: y) }
    }
    func turn(_ dx: Float, _ dy: Float) {
        navigate {
            $0.yaw += dx * 0.15; $0.pitch = max(-89, min(89, $0.pitch - dy * 0.15))
        }
    }
    func pan(_ dx: Float, _ dy: Float, height: Float, at p: V3? = nil) {
        let v = view(1);
        if viewKind.isOrtho {
            halt(); busy(); orthoCentre -= (v.right * dx - v.up * dy) * (2 * orthoScale / height)
        } else {
            let depth = dot((p ?? middle) - v.pos, v.forward), y = ground;
            navigate { $0.pan(SIMD2(dx, dy), depth: depth, height: height, floor: y) }
        }
    }
    func zoom(_ k: Float, toward p: V3? = nil) {
        if viewKind.isOrtho {
            halt(); busy(); let old = orthoScale; orthoScale = max(1, min(5000, old * exp(-k)));
            if let p { orthoCentre += (p - orthoCentre) * (1 - orthoScale / old) }
        } else {
            let c = p ?? middle, y = ground; navigate { $0.zoom(k, toward: c, floor: y) }
        }
    }
    /// Goes right, up and forward for a moment, faster when the land is far below.
    func walk(_ d: V3, _ seconds: Float, fast: Bool) {
        guard d != .zero, !viewKind.isOrtho else { return };
        let p = eye.pos,
            land = land(under: V3(p.x, p.y + 20, p.z), shown),
            far = CameraValues.pace(above: land.map { p.y - $0 } ?? 100)
        ; let step = normalize(d) * far * seconds * (fast ? 4 : 1); navigate { $0.walk(step, land: land) }
    }
    /// The point to move around when the pointer shows none.
    var middle: V3 { box(shown).map { ($0.0 + $0.1) / 2 } ?? focus + V3(0, 8, 0) }

    // MARK: going to a place
    func frame(all: Bool = false) {
        let s = shown,
            every = s.objects.filter {
                !$0.hidden && $0.kind != .plane && $0.kind != .slab && $0.kind != .light && $0.kind != .path
            }.map(\.id)
        ;
        guard let b = box(s, all || selection.isEmpty ? Set(every) : selection) else { return };
        let c = (b.0 + b.1) / 2, r = max(2, length(b.1 - b.0) / 2); var n = place;
        if viewKind.isOrtho {
            n.centre = c; n.scale = r * 1.3
        } else {
            let v = view(1); var f = v.forward; f.y = min(f.y, -0.15); f = normalize(f);
            var k = Camera(); k.v = n.eye; k.v.pos = c - f * r / sin(atan(v.scale)) * 1.15; k.look(at: c); n.eye = k.v;
            if !(viewKind == .camera && cameraFollows) { n.kind = .director }
        }; go(n)
    }
    /// Glides there and remembers where the view was.
    func go(_ n: Place, remember: Bool = true) {
        let from = place; guard n != from else { return }; if remember { trail.leave(from) }; halt();
        if n.kind == .camera {
            if from.kind == .camera && cameraFollows { edit("Move Camera") { $0.camera.v = n.eye } };
            viewKind = .camera; return
        }
        let same = n.kind.isOrtho == from.kind.isOrtho && (!n.kind.isOrtho || n.kind == from.kind)
        if !n.kind.isOrtho { director = same ? from.eye : n.eye }; viewKind = n.kind;
        guard same, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { arrive(n); return }
        let start = Date(); moving = true; rest?.invalidate();
        glide = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let m = self else { t.invalidate(); return };
            let x = min(1, Date().timeIntervalSince(start) / Self.travel), k = Float(1 - pow(1 - x, 3));
            if x >= 1 { m.halt(); m.arrive(n); return };
            if n.kind.isOrtho {
                m.orthoCentre = simd_mix(from.centre, n.centre, V3(repeating: k));
                m.orthoScale = from.scale + (n.scale - from.scale) * k
            } else {
                m.director = from.eye.mixed(n.eye, k)
            }
        }
    }
    private func arrive(_ n: Place) {
        if n.kind.isOrtho { orthoCentre = n.centre; orthoScale = n.scale } else { director = n.eye }
    }
    /// Stops a move that is under way, where it is.
    private func halt() {
        guard glide != nil else { return }; glide?.invalidate(); glide = nil; moving = false
    }
    func back() { if let p = trail.goBack(from: place) { go(p, remember: false) } }
    func forward() { if let p = trail.goForward(from: place) { go(p, remember: false) } }
    func see(_ k: ViewKind) {
        var n = place; n.kind = k; n.eye = k == .camera ? shown.camera.v : director; go(n)
    }

    // MARK: the camera
    /// Puts the camera where the view is, free of anything that would turn it elsewhere.
    func placeCamera() {
        guard viewKind == .director else {
            note = Note("Choose the Perspective view first, with ⌘2.", .notice); return
        }; let v = director; halt(); trail.leave(place); viewKind = .camera
        edit("Place Camera") {
            $0.camera.target = nil; $0.camera.followPath = nil; $0.camera.v = v
        }; note = Note("The camera is here now")
    }
    func recall(_ i: Int) {
        guard let v = scene.savedCameras[i] else {
            note = Note("View \(i + 1) is empty. Press ⌥⇧\(i + 1) to save one."); return
        }; var n = place; n.eye = v; n.kind = viewKind == .camera && cameraFollows ? .camera : .director; go(n)
    }
    func store(_ i: Int) {
        let v = eye; edit("Save View") { $0.savedCameras[i] = v }; note = Note("Saved as view \(i + 1)")
    }
}

// MARK: controls on the picture
/// What the view shows, and whether moving it moves the camera.
struct ViewLabel: View {
    @ObservedObject var model: Model
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: model.viewKind.symbol).foregroundStyle(.secondary).accessibilityHidden(true);
            Text(model.viewKind.rawValue).fontWeight(.medium);
            if !model.viewKind.isOrtho {
                Text("\(Int((12 / model.view(1).scale).rounded())) mm").foregroundStyle(.secondary)
                    .monospacedDigit().help("Focal length on a 35 mm camera")
            }
            if model.viewKind == .camera {
                IconButton(
                    model.cameraFollows
                        ? "Moving the view moves the camera. Click to lock the camera."
                        : "The camera is locked. Click to move it with the view.",
                    model.cameraFollows ? "lock.open.fill" : "lock.fill"
                ) { model.cameraFollows.toggle() }.foregroundStyle(model.cameraFollows ? Color.orange : .secondary)
            }
        }.font(.system(size: 12)).frame(height: 28).padding(.leading, 10)
            .padding(.trailing, model.viewKind == .camera ? 2 : 10).modifier(Quiet())
    }
}
/// Frame, back and camera, under the right hand corner of the picture.
struct ViewButtons: View {
    @ObservedObject var model: Model
    var body: some View {
        HStack(spacing: 0) {
            IconButton("Previous view (⌘[)", "arrow.uturn.backward") { model.back() };
            IconButton("Frame the selection (F)", "viewfinder") { model.frame() };
            if model.viewKind == .camera {
                IconButton("Perspective view (⌘2)", "cube.transparent") { model.see(.director) }
            } else {
                IconButton("See through the camera (⌘1)", "video") { model.see(.camera) }
            }
            if model.viewKind == .director {
                IconButton("Put the camera here (⌥⌘0)", "video.badge.checkmark") { model.placeCamera() }
            }
        }.padding(.horizontal, 3).frame(height: 30).modifier(Quiet())
    }
}
/// Lies back until the pointer comes.
private struct Quiet: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(hover ? 1 : 0.7).onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
    }
}
/// The directions of the scene. Drag it to orbit, or click an end to look along that axis.
struct AxisBall: View {
    @ObservedObject var model: Model; @State private var last: CGSize?
    static let side: CGFloat = 72, reach: CGFloat = 25
    static let ends: [(name: String, axis: V3, kind: ViewKind, color: Color)] = [
        ("X", V3(1, 0, 0), .right, .red), ("Y", V3(0, 1, 0), .top, .green), ("Z", V3(0, 0, 1), .back, .blue),
        ("", V3(-1, 0, 0), .left, .red), ("", V3(0, -1, 0), .bottom, .green), ("", V3(0, 0, -1), .front, .blue),
    ]
    /// Each end, from the farthest to the nearest.
    static func placed(_ v: Viewpoint) -> [(end: Int, at: CGPoint, depth: Float)] {
        ends.indices.map { i in
            let a = ends[i].axis, x = CGFloat(dot(a, v.right)), y = CGFloat(dot(a, v.up));
            return (i, CGPoint(x: side / 2 + x * reach, y: side / 2 - y * reach), dot(a, v.forward))
        }.sorted { $0.depth > $1.depth }
    }
    static func hit(_ p: CGPoint, _ v: Viewpoint) -> ViewKind? {
        placed(v).last { hypot($0.at.x - p.x, $0.at.y - p.y) < 10 }.map { ends[$0.end].kind }
    }
    var body: some View {
        let v = model.view(1);
        Canvas { c, _ in
            let o = CGPoint(x: Self.side / 2, y: Self.side / 2);
            for q in Self.placed(v) {
                let e = Self.ends[q.end], fade = q.depth > 0.1 ? 0.5 : 1, named = !e.name.isEmpty,
                    r: CGFloat = named ? 8 : 5, ring = CGRect(x: q.at.x - r, y: q.at.y - r, width: 2 * r, height: 2 * r)
                if named {
                    var p = Path(); p.move(to: o); p.addLine(to: q.at);
                    c.stroke(p, with: .color(e.color.opacity(fade)), lineWidth: 2)
                }
                c.fill(Path(ellipseIn: ring), with: .color(e.color.opacity(named ? fade : 0.35 * fade)));
                if named {
                    c.draw(Text(e.name).font(.system(size: 9, weight: .bold)).foregroundStyle(.white), at: q.at)
                }
            }
        }.frame(width: Self.side, height: Self.side).background(.regularMaterial, in: Circle()).contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { d in
                    if last == nil && hypot(d.translation.width, d.translation.height) < 3 { return };
                    let l = last ?? .zero; last = d.translation;
                    if model.viewKind.isOrtho { model.leaveFlat() };
                    model.orbit(Float(d.translation.width - l.width), Float(d.translation.height - l.height))
                }.onEnded { d in
                    if last == nil, let k = Self.hit(d.startLocation, v) { model.see(k) }; last = nil
                }
            ).help("Drag to orbit. Click an end to look along it.").accessibilityLabel("View direction")
            .accessibilityValue(model.viewKind.rawValue)
    }
}
struct Hints: View {
    @ObservedObject var run: RenderRun; let flat: Bool
    @AppStorage("fingersPan") private var fingersPan = false
    var body: some View {
        Text(
            flat
                ? "Right-drag or two fingers: pan   ·   Wheel or pinch: closer   ·   F: frame"
                : fingersPan
                    ? "Right-drag: orbit   ·   Two fingers: pan   ·   Wheel or pinch: closer   ·   F: frame"
                    : "Right-drag or two fingers: orbit   ·   ⇧: pan   ·   Wheel or pinch: closer   ·   F: frame"
        ).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 10).frame(height: 22)
            .background(.regularMaterial, in: Capsule()).allowsHitTesting(false)
            .opacity(run.result == nil || run.running ? 1 : 0)
    }
}
