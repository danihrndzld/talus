import SwiftUI
import TalusCore
import simd

struct Viewport: NSViewRepresentable {
    @ObservedObject var model: Model; @ObservedObject var run: RenderRun
    func makeNSView(context: Context) -> ViewportView { ViewportView(model) }
    func updateNSView(_ v: ViewportView, context: Context) { v.refresh() }
}

/// Shows the live picture, draws wireframes and handles on top, and turns mouse work into edits.
final class ViewportView: NSView {
    let model: Model, live = LiveRenderer("viewport"), card = CALayer(), picture = CALayer(), final = CALayer(),
        bar = CALayer(),
        overlay = Overlay()
    private struct Request: Equatable {
        var scene: Scene, view: String, size: CGSize, mode: RenderMode, time: Double, samples: Int
    }
    private var last: Request?, drag = Drag.none, start = CGPoint.zero, previous = CGPoint.zero, moved = false,
        base: [UUID: float4x4] = [:], pivot = V3(), marquee: CGRect?, readout: (String, CGPoint)?,
        anchor: (V3, Date, CGPoint)?, framed: UUID?,
        pull = SIMD2<Float>(), again = false, passed: [UUID] = [], hover: UUID?, near: Int?, hoverRound = 0,
        held = Set<UInt16>(), walker: Timer?, stepped = Date(),
        // how far the drag went before the last press or release of Option
        hand: Hand?, turning = Magnet(), gone = V3(), facing = false
    private static let lookout = DispatchQueue(label: "app.talus.hover", qos: .userInitiated)
    enum Drag { case none, marquee, area, orbit, turn, pan, move, axis(Int), point(UUID, Int) }
    final class Overlay: NSView {
        weak var owner: ViewportView?; override var isFlipped: Bool { true };
        override func hitTest(_ p: NSPoint) -> NSView? { nil }; override func draw(_ r: NSRect) { owner?.drawOverlay() }
    }

    init(_ m: Model) {
        model = m; super.init(frame: .zero); wantsLayer = true;
        card.backgroundColor = NSColor(white: 0.13, alpha: 1).cgColor; layer?.addSublayer(card);
        card.shadowOpacity = Float(Lift.floating.shade); card.shadowRadius = Lift.floating.blur;
        card.shadowOffset = CGSize(width: 0, height: Lift.floating.drop);
        picture.masksToBounds = true; final.masksToBounds = true; picture.contentsGravity = .resize;
        picture.magnificationFilter = .linear; layer?.addSublayer(picture); final.contentsGravity = .resizeAspect;
        final.minificationFilter = .trilinear; layer?.addSublayer(final);
        bar.backgroundColor = NSColor.controlAccentColor.cgColor; bar.cornerRadius = Space.xs / 2;
        bar.anchorPoint = .zero;
        layer?.addSublayer(bar); overlay.owner = self; overlay.autoresizingMask = [.width, .height];
        addSubview(overlay); setAccessibilityElement(true); setAccessibilityRole(.image);
        setAccessibilityLabel("Scene view")
    }
    /// The menu bar works on the scene of the main window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); NotificationCenter.default.removeObserver(self);
        guard let w = window else { return }
        NotificationCenter.default.addObserver(
            self, selector: #selector(becameMain), name: NSWindow.didBecomeMainNotification, object: w);
        if w.isMainWindow || Front.shared.model == nil { becameMain() }
    }
    @objc private func becameMain() { Front.shared.show(model) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }; override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    /// The space around the picture follows the light or dark look of the Mac.
    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua;
        layer?.backgroundColor = NSColor(white: dark ? 0.11 : 0.89, alpha: 1).cgColor
    }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func layout() { super.layout(); overlay.frame = bounds; refresh() }
    /// Where the view sits. The camera shows only the picture, and the other views fill the window around it.
    var area: CGRect { model.viewKind == .camera ? frameArea : bounds }
    /// Where the picture that Render draws sits, in the proportions of the document.
    var frameArea: CGRect {
        guard bounds.width > 64, bounds.height > 64 else { return bounds };
        let a = CGFloat(max(1, model.scene.render.width)) / CGFloat(max(1, model.scene.render.height)),
            b = bounds.insetBy(dx: Space.l, dy: Space.l)
        ; let w = min(b.width, b.height * a), h = w / a;
        return CGRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h)
    }
    var size: SIMD2<Float> { SIMD2(Float(area.width), Float(area.height)) }
    func refresh() {
        overlay.needsDisplay = true; let r = area, f = frameArea;
        model.overscan = Float(bounds.height / max(1, f.height));
        CATransaction.begin(); CATransaction.setDisableActions(true);
        card.frame = r;
        card.shadowPath = CGPath(rect: card.bounds, transform: nil);
        picture.frame = r; picture.isHidden = model.display == .wire || !model.livePreview
        let run = model.run; final.isHidden = !run.showing || run.image == nil; final.contents = run.image;
        final.backgroundColor = run.part == nil ? NSColor(white: 0.13, alpha: 1).cgColor : nil;
        final.frame =
            run.part.map {
                CGRect(
                    x: f.minX + $0.minX * f.width, y: f.minY + $0.minY * f.height, width: $0.width * f.width,
                    height: $0.height * f.height)
            } ?? f
        bar.isHidden = !run.running; CATransaction.commit();
        if run.running {
            bar.frame = CGRect(
                x: f.minX, y: min(f.maxY + Space.xs, bounds.maxY - Space.xs),
                width: max(Space.xs, f.width * run.fraction),
                height: Space.xs)
        }
        window?.invalidateCursorRects(for: self);
        if run.showing && run.image != nil && run.part == nil && model.viewKind == .camera {
            live.stop(); last = nil; return
        }
        guard r.width > 16, r.height > 16, !picture.isHidden, model.sheet == nil else {
            live.stop(); last = nil; return
        }
        var s = model.seen;
        if model.solo, !model.selection.isEmpty {
            let keep = model.selection.reduce(into: Set<UUID>()) {
                $0.formUnion(s.descendants($1)); $0.formUnion(model.ancestors($1, s))
            }; for i in s.objects.indices where !keep.contains(s.objects[i].id) { s.objects[i].hidden = true }
        }
        s.timeline = Timeline();
        let k = window?.backingScaleFactor ?? 2, scale = min(k, 1600 / r.width),
            v = model.view(size.x / size.y)
        ;
        let q = Request(
            scene: s, view: "\(v)", size: CGSize(width: r.width * scale, height: r.height * scale), mode: model.mode,
            time: model.time,
            // around a final picture the view stays as it is
            samples: run.showing
                ? last?.samples ?? 4
                : model.playing ? 1 : run.running ? 4 : max(4, min(64, s.render.samples)));
        guard q != last else { return }; last = q
        live.start(
            s, view: v, width: Int(q.size.width), height: Int(q.size.height), mode: q.mode, time: q.time,
            selection: model.selection, samples: q.samples
        ) { [weak self] res, _ in
            guard let me = self else { return };
            switch res {
            case .success(let i):
                CATransaction.begin(); CATransaction.setDisableActions(true); me.picture.contents = i;
                CATransaction.commit();
            case .failure(let e):
                me.model.note = Note(
                    e,
                    retry: { [weak me] in
                        me?.last = nil; me?.refresh()
                    })
            }
        }
    }

    // MARK: drawing
    func project(_ p: V3) -> CGPoint? {
        model.view(size.x / size.y).project(p, size).map {
            CGPoint(x: CGFloat($0.x) + area.minX, y: CGFloat($0.y) + area.minY)
        }
    }
    private func drawOverlay() {
        let s = model.shown, w = s.worlds(), v = model.view(size.x / size.y), a = area;
        NSBezierPath(rect: a).addClip();
        defer { drawTop(a) }; if model.run.showing && model.run.image != nil { return }
        func pt(_ p: V3) -> CGPoint? {
            v.project(p, size).map { CGPoint(x: CGFloat($0.x) + a.minX, y: CGFloat($0.y) + a.minY) }
        }
        func line(_ p: [V3], _ path: NSBezierPath) {
            var pen = false;
            for q in p {
                if let c = pt(q), abs(c.x) < 2e4, abs(c.y) < 2e4 {
                    pen ? path.line(to: c) : path.move(to: c); pen = true
                } else {
                    pen = false
                }
            }
        }
        if model.display == .wire || v.projection == .orthographic {
            let g = NSBezierPath(); g.lineWidth = 0.5;
            for i in -10...10 {
                let x = Float(i) * 20; line((-10...10).map { V3(x, 0, Float($0) * 20) }, g);
                line((-10...10).map { V3(Float($0) * 20, 0, x) }, g)
            }; NSColor(white: 1, alpha: 0.18).setStroke(); g.stroke()
        }
        let family = model.selection.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) },
            over = hover.map(s.descendants) ?? []
        ;
        for o in s.objects where !o.hidden {
            let sel = family.contains(o.id), lit = !sel && over.contains(o.id);
            guard sel || lit || model.display != .render || o.kind == .light || o.kind == .path, let m = w[o.id] else {
                continue
            }
            let p = NSBezierPath(); p.lineWidth = sel ? 1.5 : lit ? 1.2 : 0.7;
            let c = familyColors[max(0, min(familyColors.count - 1, o.family))]
            if o.kind == .group {
                guard model.selection.contains(o.id) else { continue }; let b = s.bounds(o, w);
                for e in Wire.box { line(e.map { b.0 + (b.1 - b.0) * ($0 + 0.5) }, p) }
            } else {
                for l in Wire.lines(o, s, fine: sel) { line(l.map(m.point), p) }
            }
            (sel
                ? NSColor.controlAccentColor
                : lit
                    ? NSColor.white.withAlphaComponent(0.85)
                    : NSColor(
                        red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z),
                        alpha: model.display == .wire ? 0.9 : 0.55)).setStroke();
            p.stroke()
            if o.kind == .path && sel {
                for q in o.points {
                    if let c = pt(m.point(q)) {
                        NSColor.white.setFill();
                        NSBezierPath(ovalIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)).fill()
                    }
                }
            }
        }
        if model.viewKind != .camera {
            let cv = Viewpoint(s.camera), p = NSBezierPath(),
                asp = Float(s.render.width) / Float(max(1, s.render.height))
            ; p.lineWidth = 1;
            let right: V3 = cv.right * (cv.scale * asp), up: V3 = cv.up * cv.scale,
                corners: [(Float, Float)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)],
                c = corners.map { (x: Float, y: Float) -> V3 in
                    let d: V3 = cv.forward + right * x + up * y; return cv.pos + d * 25
                }
            ; line(c + [c[0]], p); for q in c { line([cv.pos, q], p) }; NSColor.systemYellow.setStroke(); p.stroke()
        }
        drawTouch(line); drawHandles();
        if model.moving, !model.viewKind.isOrtho, let a = anchor, let c = pt(a.0) {
            let dot = NSBezierPath(ovalIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)); dot.lineWidth = 1;
            NSColor.white.setFill(); dot.fill(); NSColor.black.withAlphaComponent(0.5).setStroke(); dot.stroke()
        }
        if let q = marquee {
            NSColor.controlAccentColor.withAlphaComponent(0.15).setFill(); q.fill(using: .sourceOver);
            NSColor.controlAccentColor.setStroke(); NSBezierPath(rect: q).stroke()
        }
    }
    /// The side of the box that holds to something, in the yellow of macOS guides.
    private func drawTouch(_ line: ([V3], NSBezierPath) -> Void) {
        guard let holds = hand?.holds, !holds.isEmpty, let b = model.box(model.shown) else { return }
        let p = NSBezierPath(); p.lineWidth = 1.5
        for h in holds {
            let i = (h.axis + 1) % 3, j = (h.axis + 2) % 3
            line(
                [(b.0, b.0), (b.1, b.0), (b.1, b.1), (b.0, b.1), (b.0, b.0)].map { x, y in
                    var q = V3(); q[h.axis] = h.high ? b.1[h.axis] : b.0[h.axis]; q[i] = x[i]; q[j] = y[j]; return q
                }, p)
        }
        NSColor.systemYellow.setStroke(); p.stroke()
    }
    private static let axisColors = [NSColor.systemRed, .systemGreen, .systemBlue]
    /// The part under the pointer, or in the hand, is thicker.
    private var chosenAxis: Int? { if case .axis(let i) = drag { return i }; return near }
    private func drawHandles() {
        if model.tool == .rotate { drawRings(); return }; guard let (c, ends) = handles() else { return };
        for (i, e) in ends.enumerated() {
            let col = Self.axisColors[i], big = chosenAxis == i, p = NSBezierPath(), h: CGFloat = big ? 8 : 6.5;
            p.lineWidth = big ? 4.5 : 3; p.lineCapStyle = .round; p.move(to: c); p.line(to: e); col.setStroke();
            p.stroke(); col.setFill(); let r = CGRect(x: e.x - h, y: e.y - h, width: 2 * h, height: 2 * h);
            (model.tool == .scale ? NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2) : NSBezierPath(ovalIn: r))
                .fill();
            letter(i, CGPoint(x: e.x + h + 3, y: e.y - 7))
        }
    }
    private func letter(_ i: Int, _ p: CGPoint) {
        (["X", "Y", "Z"][i] as NSString).draw(
            at: p,
            withAttributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .bold),
                .foregroundColor: Self.axisColors[i],
            ])
    }
    /// The half of each ring that faces away is faint.
    private func drawRings() {
        guard let (c, len) = grip() else { return }; let v = model.view(1);
        for i in 0..<3 {
            let front = NSBezierPath(), back = NSBezierPath(), big = chosenAxis == i,
                ring = (0...Self.ringSteps).map { onRing(c, i, len, $0) }
            ;
            for (a, b) in zip(ring, ring.dropFirst()) {
                guard let x = project(a), let y = project(b) else { continue };
                let q = dot((a + b) / 2 - c, v.forward) > len * 0.02 ? back : front; q.move(to: x); q.line(to: y)
            }
            for (q, faint) in [(back, true), (front, false)] {
                q.lineWidth = faint ? 1.5 : big ? 4.5 : 3; q.lineCapStyle = .round;
                Self.axisColors[i].withAlphaComponent(faint ? 0.35 : 1).setStroke(); q.stroke()
            }
        }
    }
    /// The frame of the picture, composition grid, render area and drag readout.
    private func drawTop(_ whole: CGRect) {
        let a = frameArea; if a != whole { drawFrame(a, in: whole) }
        if model.guides, model.viewKind == .camera {
            for (w, c) in [
                (CGFloat(2.5), NSColor.black.withAlphaComponent(0.25)), (1, NSColor.white.withAlphaComponent(0.6)),
            ] {
                let p = NSBezierPath(); p.lineWidth = w;
                for k: CGFloat in [1.0 / 3, 2.0 / 3] {
                    p.move(to: CGPoint(x: a.minX + a.width * k, y: a.minY));
                    p.line(to: CGPoint(x: a.minX + a.width * k, y: a.maxY));
                    p.move(to: CGPoint(x: a.minX, y: a.minY + a.height * k));
                    p.line(to: CGPoint(x: a.maxX, y: a.minY + a.height * k))
                }; c.setStroke(); p.stroke()
            }
        }
        if let r = model.region, !model.run.showing {
            let q = CGRect(
                x: a.minX + r.minX * a.width, y: a.minY + r.minY * a.height, width: r.width * a.width,
                height: r.height * a.height);
            let out = NSBezierPath(rect: a); out.append(NSBezierPath(rect: q)); out.windingRule = .evenOdd;
            NSColor.black.withAlphaComponent(0.4).setFill(); out.fill(); NSColor.white.setStroke();
            NSBezierPath(rect: q.insetBy(dx: -0.5, dy: -0.5)).stroke()
            let z = model.pictureSize(Prefs.d.double(forKey: "renderScale"), false);
            tag(
                "\(Int(r.width * CGFloat(z.0))) × \(Int(r.height * CGFloat(z.1)))", CGPoint(x: q.minX, y: q.maxY + 6), a
            )
        }
        if let (t, p) = readout { tag(t, CGPoint(x: p.x + Space.l, y: p.y + Space.l), whole) }
    }
    /// Four corners show what Render draws. Around a final picture the rest of the view steps back.
    private func drawFrame(_ a: CGRect, in whole: CGRect) {
        if model.run.showing && model.run.image != nil {
            let out = NSBezierPath(rect: whole); out.append(NSBezierPath(rect: a)); out.windingRule = .evenOdd;
            NSColor.black.withAlphaComponent(0.5).setFill(); out.fill(); return
        }
        let p = NSBezierPath(), n = Space.l
        for (x, dx) in [(a.minX, n), (a.maxX, -n)] {
            for (y, dy) in [(a.minY, n), (a.maxY, -n)] {
                p.move(to: CGPoint(x: x + dx, y: y)); p.line(to: CGPoint(x: x, y: y));
                p.line(to: CGPoint(x: x, y: y + dy))
            }
        }
        for (w, c) in [(CGFloat(3), NSColor.black.withAlphaComponent(0.25)), (1.5, NSColor.white)] {
            p.lineWidth = w; c.setStroke(); p.stroke()
        }
    }
    private func tag(_ t: String, _ p: CGPoint, _ a: CGRect) {
        let
            s = NSAttributedString(
                string: t,
                attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium),
                    .foregroundColor: NSColor.white,
                ]), z = s.size()
        ;
        let r = CGRect(
            x: max(a.minX + Space.xs, min(a.maxX - z.width - 2 * Space.s - Space.xs, p.x)),
            y: max(a.minY + Space.xs, min(a.maxY - z.height - Space.s - Space.xs, p.y)),
            width: z.width + 2 * Space.s, height: z.height + Space.s);
        NSColor.black.withAlphaComponent(0.72).setFill();
        NSBezierPath(roundedRect: r, xRadius: Radius.small, yRadius: Radius.small).fill();
        s.draw(at: CGPoint(x: r.minX + Space.s, y: r.minY + Space.xs))
    }
    static func words(_ d: V3) -> String {
        let p = (0..<3).filter { abs(d[$0]) >= 0.05 }.map {
            "\(["X", "Y", "Z"][$0]) \(d[$0] < 0 ? "−" : "+")\(String(format: "%.1f", abs(d[$0])))"
        }; return p.isEmpty ? "0.0" : p.joined(separator: "  ")
    }
    override func resetCursorRects() { if model.drawingRegion { addCursorRect(frameArea, cursor: .crosshair) } }
    /// The middle of the selection and the length of its handles, which look equally long at any distance.
    private func grip() -> (V3, Float)? {
        guard !model.selection.isEmpty, !model.tops(model.shown).isEmpty, let b = model.box(model.shown) else {
            return nil
        };
        let c = (b.0 + b.1) / 2, v = model.view(1),
            far = v.projection == .orthographic ? 1 : max(0.1, dot(c - v.pos, v.forward))
        ; return (c, far * v.scale * (model.tool == .rotate ? 0.34 : 0.22))
    }
    /// Screen position of the selection's centre and the ends of its three axis handles.
    func handles() -> (CGPoint, [CGPoint])? {
        guard let (c, len) = grip(), let o = project(c) else { return nil };
        let e = (0..<3).compactMap { i -> CGPoint? in
            var a = V3.zero; a[i] = len; return project(c + a)
        }; return e.count == 3 ? (o, e) : nil
    }
    private static let ringSteps = 48
    private func onRing(_ c: V3, _ axis: Int, _ len: Float, _ step: Int) -> V3 {
        Handle.onRing(c, axis: axis, radius: len, angle: Float(step) / Float(Self.ringSteps) * 2 * .pi)
    }
    /// The places of a ring that face the viewer, on the screen, with their step.
    func ring(_ axis: Int) -> [(step: Int, at: CGPoint)] {
        guard let (c, len) = grip() else { return [] }; let f = model.view(1).forward;
        return (0..<Self.ringSteps).compactMap { k in
            let p = onRing(c, axis, len, k); if dot(p - c, f) > len * 0.02 { return nil };
            return project(p).map { (k, $0) }
        }
    }
    private func flat(_ p: CGPoint) -> SIMD2<Float> { SIMD2(Float(p.x), Float(p.y)) }
    /// The handle at a point of the screen.
    private func axis(at p: CGPoint) -> Int? {
        if model.tool == .rotate {
            let d = (0..<3).map { i in ring(i).map { hypot($0.at.x - p.x, $0.at.y - p.y) }.min() ?? .infinity },
                i = (0..<3).min { d[$0] < d[$1] }!
            ; return d[i] < 9 ? i : nil
        }; guard let (c, ends) = handles() else { return nil };
        if let i = ends.indices.first(where: { hypot(ends[$0].x - p.x, ends[$0].y - p.y) < 13 }) { return i }
        // near the middle the three lines meet, so a drag there moves the object itself
        return hypot(c.x - p.x, c.y - p.y) < 14
            ? nil : ends.indices.first { Handle.distance(flat(p), to: [flat(c), flat(ends[$0])]) < 6 }
    }
    /// How the place where a ring was grabbed moves on the screen for each radian.
    private func grab(_ axis: Int, _ p: CGPoint) {
        guard let (c, len) = grip(),
            let k = ring(axis).min(by: {
                hypot($0.at.x - p.x, $0.at.y - p.y) < hypot($1.at.x - p.x, $1.at.y - p.y)
            }), let next = project(onRing(c, axis, len, k.step + 1))
        else { pull = .zero; return };
        pull = (flat(next) - flat(k.at)) * Float(Self.ringSteps) / (2 * .pi)
    }

    // MARK: pointer
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea);
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self))
    }
    override func mouseExited(with e: NSEvent) { light(nil, nil) }
    override func mouseMoved(with e: NSEvent) { look(convert(e.locationInWindow, from: nil)) }
    /// Lights up the handle or the object under the pointer. The ray runs aside, so the pointer never waits.
    func look(_ p: CGPoint) {
        hoverRound += 1; let round = hoverRound;
        guard area.contains(p), !model.moving, !model.run.showing, !model.drawingRegion else { light(nil, nil); return }
        if let i = axis(at: p) { light(nil, i); return }; if near != nil { light(nil, nil) };
        let s = model.shown, v = model.view(size.x / size.y), z = size, a = area.origin, t = Date();
        Self.lookout.async { [weak self] in
            // a newer move of the pointer makes this one useless
            guard Date().timeIntervalSince(t) < 0.1 else { return };
            let id = Self.trace(s, v, z, CGPoint(x: p.x - a.x, y: p.y - a.y))?.id;
            DispatchQueue.main.async {
                guard let me = self, me.hoverRound == round else { return };
                let top = id.map(me.outer), k = top.flatMap { me.model.shown[$0]?.kind };
                me.light(k == .plane || k == .slab ? nil : top, nil)
            }
        }
    }
    private func light(_ o: UUID?, _ i: Int?) {
        guard hover != o || near != i else { return }; hover = o; near = i; overlay.needsDisplay = true;
        (i == nil ? NSCursor.arrow : .openHand).set()
    }
    var lit: UUID? { hover }

    // MARK: mouse
    private func ray(_ p: CGPoint) -> (V3, V3) {
        let v = model.view(1), a = area, x = Float((p.x - a.minX) / a.width) * 2 - 1,
            y = 1 - Float((p.y - a.minY) / a.height) * 2, asp = size.x / size.y, across: V3 = v.right * (x * asp),
            side: V3 = (across + v.up * y) * v.scale
        ; return v.projection == .orthographic ? (v.pos + side, v.forward) : (v.pos, normalize(v.forward + side))
    }
    /// The plane that things move on: level ground, or facing the viewer with Option held.
    private func plane(facing: Bool) -> V3 {
        let f = model.view(1).forward
        return facing || model.viewKind.isOrtho || abs(f.y) < 0.02 ? f : V3(0, 1, 0)
    }
    /// Where the pointer meets the plane through the pivot.
    private func hit(_ p: CGPoint, facing: Bool) -> V3? {
        let (o, d) = ray(p), n = plane(facing: facing), k = dot(d, n)
        guard abs(k) > 1e-4 else { return nil }; let t = dot(pivot - o, n) / k;
        return t > 0 && t < 20000 ? o + d * t : nil
    }
    /// The object at a point of the view, as if the ones in `gone` were not there.
    func pick(_ p: CGPoint, without gone: Set<UUID> = []) -> UUID? {
        var s = model.shown; let w = s.worlds();
        for i in s.objects.indices where gone.contains(s.objects[i].id) { s.objects[i].hidden = true }
        for o in s.objects.reversed() where !o.hidden && (o.kind == .light || o.kind == .path) {
            let ps = o.kind == .path ? o.points : [.zero];
            for q in ps { if let c = project(w[o.id]!.point(q)), hypot(c.x - p.x, c.y - p.y) < 12 { return o.id } }
        }
        return probe(p, s)?.id
    }
    /// The object at a point of the picture and where its surface is.
    private func probe(_ p: CGPoint, _ s: Scene? = nil) -> (id: UUID, at: V3)? {
        guard area.contains(p),
            let q = Self.trace(
                s ?? model.shown, model.view(size.x / size.y), size, CGPoint(x: p.x - area.minX, y: p.y - area.minY))
        else { return nil }; let (o, d) = ray(p); return (q.id, o + d * q.far)
    }
    /// One ray through a picture of the given size.
    private static func trace(_ s: Scene, _ v: Viewpoint, _ size: SIMD2<Float>, _ p: CGPoint) -> (id: UUID, far: Float)?
    {
        let w = Int(size.x), h = Int(size.y);
        guard let j = try? Renderer.shared.get().job(s, view: v, width: w, height: h, mode: .objectID) else {
            return nil
        }; let x = max(0, min(w - 1, Int(p.x))), y = max(0, min(h - 1, Int(p.y)));
        j.region = (x, y, 1, 1); guard (try? j.step()) != nil else { return nil };
        let q = j.pixel(x, y), id = Int(q.x) - 1; return j.ids.indices.contains(id) ? (j.ids[id], q.y) : nil
    }
    /// The point that a gesture moves around: the surface under the pointer, else the ground, else the selection. It stays the same until the gesture ends.
    private func hold(_ p: CGPoint, fresh: Bool = false) -> V3 {
        if !fresh, let a = anchor, Date().timeIntervalSince(a.1) < 0.3, hypot(a.2.x - p.x, a.2.y - p.y) < 6 {
            anchor?.1 = Date(); return a.0
        }
        let v = model.view(1), (o, d) = ray(p); var at = model.middle;
        if model.viewKind.isOrtho {
            at = o + d * dot(model.orthoCentre - o, d)
        } else if let q = probe(p)?.at {
            at = q
        } else if d.y < -0.02, o.y > 0, -o.y / d.y < 2000 {
            at = o - d * (o.y / d.y)
        } else if model.selection.isEmpty {
            at = o + d * max(1, dot(model.middle - v.pos, v.forward))
        }
        anchor = (at, Date(), p); return at
    }
    private func outer(_ id: UUID) -> UUID {
        var id = id; let s = model.shown; while let p = s[id]?.parent, s[p]?.kind == .group { id = p }; return id
    }
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self); let p = convert(e.locationInWindow, from: nil);
        if hypot(p.x - start.x, p.y - start.y) > 4 { passed = [] }; start = p; previous = p;
        moved = false; drag = .none; again = false; gone = .zero; model.holding = true;
        if model.drawingRegion { drag = .area; return };
        if model.run.showing { model.run.showing = false }; let s = model.shown
        if e.modifierFlags.contains(.control) { roam(e, .orbit); return };
        if e.modifierFlags.contains(.option), model.selection.isEmpty,
            [nil, .plane, .slab].contains(pick(p).flatMap { s[$0]?.kind })
        {
            roam(e, .orbit); return
        }
        if let o = model.primary, o.kind == .path, model.selection.count == 1, let m = s.worlds()[o.id] {
            for (i, q) in o.points.enumerated() {
                if let c = project(m.point(q)), hypot(c.x - p.x, c.y - p.y) < 8 {
                    pivot = m.point(q); drag = .point(o.id, i); return
                }
            }
        }
        facing = e.modifierFlags.contains(.option)
        if let i = axis(at: p) { drag = .axis(i); grab(i, p); begin(); return }
        guard let id = pick(p) else {
            drag = .marquee; if !e.modifierFlags.contains(.shift) { model.selection = [] }; return
        }
        let t = e.modifierFlags.contains(.command) || e.clickCount > 1 ? id : outer(id)
        if e.modifierFlags.contains(.shift) {
            if model.selection.contains(t) { model.selection.remove(t) } else { model.selection.insert(t) }
        } else if !model.selection.contains(t) {
            if passed.contains(t) { again = true } else { model.selection = [t]; passed = [] }
        } else if model.selection == [t], e.modifierFlags.isDisjoint(with: [.command, .option]), e.clickCount == 1 {
            again = true
        }
        if s[t]?.kind == .plane { drag = .marquee } else { drag = .move; begin() }
    }
    /// Starts to move the view around what is under the pointer. A flat view only slides.
    private func roam(_ e: NSEvent, _ d: Drag) {
        previous = convert(e.locationInWindow, from: nil); start = previous; _ = hold(start, fresh: true);
        drag = model.viewKind.isOrtho ? .pan : d
    }
    private func begin() {
        let s = model.shown; base = s.worlds(); if let b = model.box(s) { pivot = (b.0 + b.1) / 2 }
        hand = Hand(s, moving: Set(model.tops(s).map { s.objects[$0].id })); turning = Magnet(grab: 4, keep: 10)
    }
    /// Where a unit along an axis goes on the screen, and how far one point of the screen moves things along it.
    private func along(_ i: Int) -> (way: SIMD2<Float>, point: Float) {
        let l = max(0.5, length(pivot - model.view(1).pos) * 0.02); var u = V3.zero; u[i] = l
        guard let c = project(pivot), let q = project(pivot + u) else { return (.zero, 0.2) }
        let way = flat(q) - flat(c), n = length(way)
        // an axis that points at the viewer has no way on the screen, so up and down move along it
        return n > 0.1 ? (way / n, l / n) : (SIMD2(0, -1), 0.2)
    }
    /// Moves the selection to `d`, or to what holds it near there.
    private func carry(_ d: V3, _ axes: [Int], level: Bool, free: Bool, _ p: CGPoint) {
        guard var h = hand else { return }; let ids = model.tops(model.shown).map { model.shown.objects[$0].id }
        let point = V3(along(0).point, along(1).point, along(2).point)
        if h.move(model.snapped(d), along: axes, point: point, level: level, free: free || !model.magnet) {
            Haptics.tap()
        }
        hand = h; let hint = h.pull > 12 ? "⌥ goes through" : nil
        readout = ([Self.words(gone + h.at), h.words, hint].compactMap { $0 }.joined(separator: " · "), p)
        model.transform("Move", live: true) { n, _ in
            var m = self.base[ids[n]]!; m[3] += SIMD4(h.at, 0); return m
        }
    }
    override func mouseDragged(with e: NSEvent) { follow(convert(e.locationInWindow, from: nil), e.modifierFlags) }
    /// Shift and Option work at once, also while the pointer rests.
    override func flagsChanged(with e: NSEvent) {
        super.flagsChanged(with: e)
        switch drag {
        case .move, .axis: follow(previous, e.modifierFlags)
        default: break
        }
    }
    private func follow(_ p: CGPoint, _ keys: NSEvent.ModifierFlags) {
        let dx = Float(p.x - previous.x), dy = Float(p.y - previous.y);
        previous = p; if hypot(p.x - start.x, p.y - start.y) > 3 { moved = true }; guard moved else { return };
        let shift = keys.contains(.shift), opt = keys.contains(.option)
        let s = model.shown, ids = model.tops(s).map { s.objects[$0].id }
        switch drag {
        case .none: break
        case .orbit: model.orbit(dx, dy, around: anchor?.0);
        case .turn: model.turn(dx, dy);
        case .pan: model.pan(dx, dy, height: size.y, at: anchor?.0)
        case .area:
            let a = frameArea,
                q = CGRect(
                    x: min(p.x, start.x), y: min(p.y, start.y), width: abs(p.x - start.x), height: abs(p.y - start.y)
                ).intersection(a)
            ;
            model.region =
                q.isNull
                ? nil
                : CGRect(
                    x: (q.minX - a.minX) / a.width, y: (q.minY - a.minY) / a.height, width: q.width / a.width,
                    height: q.height / a.height)
        case .marquee:
            marquee = CGRect(
                x: min(p.x, start.x), y: min(p.y, start.y), width: abs(p.x - start.x), height: abs(p.y - start.y));
            overlay.needsDisplay = true
        case .move:
            // Option changes the plane, so the drag goes on from where the object is now
            if opt != facing { facing = opt; gone += hand?.at ?? .zero; start = p; begin() }
            guard let a = hit(start, facing: opt), let b = hit(p, facing: opt) else { return }; var d = b - a;
            let n = plane(facing: opt); var axes = (0..<3).filter { abs(n[$0]) < 0.99 }
            if shift {
                let k = abs(d.x) > abs(d.y) && abs(d.x) > abs(d.z) ? 0 : abs(d.y) > abs(d.z) ? 1 : 2;
                for i in 0..<3 where i != k { d[i] = 0 }; axes = [k]
            }
            carry(d, axes, level: abs(n.y) > 0.99, free: opt, p)
        case .axis(let i):
            var u = V3.zero; u[i] = 1; var t = matrix_identity_float4x4, k = t; t[3] = SIMD4(pivot, 1)
            switch model.tool {
            case .move:
                let (way, point) = along(i)
                carry(u * dot(flat(p) - flat(start), way) * point, [i], level: false, free: opt, p)
            case .rotate:
                var a = Handle.turn(flat(p) - flat(start), along: pull) / deg; if shift { a = (a / 15).rounded() * 15 };
                let eighth = (a / 45).rounded(), stops = [eighth - 1, eighth, eighth + 1].filter { $0 != 0 }
                let r = turning.move(
                    a, stops.map { Magnet.Contact("\($0)", $0 * 45) }, point: 1 / max(1, length(pull)) / deg,
                    free: opt || shift || !model.magnet)
                a = r.at; if r.caught { Haptics.tap() }
                readout = ("\(String(format: "%.0f", a))°", p); k = float4x4(simd_quatf(angle: a * deg, axis: u));
                model.transform("Rotate", live: true) { n, _ in t * k * t.inverse * self.base[ids[n]]! }
            case .scale:
                let f = exp(Float(p.x - start.x + start.y - p.y) * 0.006);
                readout = ("×\(String(format: "%.2f", f))", p);
                model.edit("Scale", live: true) { s in
                    let w = s.worlds();
                    for (n, j) in self.model.tops(s).enumerated() {
                        let o = s.objects[j], pm = o.parent.flatMap { w[$0] } ?? matrix_identity_float4x4;
                        var x = Xform(pm.inverse * self.base[ids[n]]!);
                        if shift {
                            x.scale *= f
                        } else {
                            let q = Xform(rot: x.rot).quat.inverse.act(u),
                                best = (0..<3).max { abs(q[$0]) < abs(q[$1]) }!
                            ; x.scale[best] *= f
                        };
                        if ids.count > 1 {
                            let wp = self.base[ids[n]]!.point(.zero); var np = wp;
                            if shift {
                                np = self.pivot + (wp - self.pivot) * f
                            } else {
                                np[i] = self.pivot[i] + (wp[i] - self.pivot[i]) * f
                            }; x.pos = pm.inverse.point(np)
                        }; s.objects[j].xf = x
                    }
                }
            }
        case .point(let id, let i):
            guard let q = hit(p, facing: opt) else { return };
            model.edit("Move Path Point", live: true) { s in
                guard let m = s.worlds()[id], var o = s[id], o.points.indices.contains(i) else { return };
                o.points[i] = m.inverse.point(self.model.snapped(q)); s[id] = o
            }
        }
    }
    override func mouseUp(with e: NSEvent) {
        if let q = marquee, q.width > 3 || q.height > 3 {
            let s = model.shown, w = s.worlds();
            let hits = s.objects.filter { o in
                guard !o.hidden, o.kind != .plane, o.kind != .group else { return false };
                let b = s.bounds(o, w),
                    outline = Wire.box.joined().compactMap { project(b.0 + (b.1 - b.0) * ($0 + 0.5)) }.map(flat)
                ;
                return Handle.holds(
                    SIMD2(Float(q.minX), Float(q.minY)), SIMD2(Float(q.maxX), Float(q.maxY)), outline)
            }.map { outer($0.id) };
            model.selection = e.modifierFlags.contains(.shift) ? model.selection.union(hits) : Set(hits)
        }
        if case .area = drag {
            model.drawingRegion = false;
            if let r = model.region, r.width * frameArea.width > 6, r.height * frameArea.height > 6 {
                model.note = Note("⌘R renders this area. Esc clears it.")
            } else {
                model.region = nil; model.note = nil
            }
        }
        if again && !moved { behind() }; marquee = nil; readout = nil; drag = .none; hand = nil; model.holding = false;
        overlay.needsDisplay = true;
        if !moved && e.modifierFlags.contains(.control) {
            NSMenu.popUpContextMenu(menu(at: convert(e.locationInWindow, from: nil)), with: e, for: self)
        }
    }
    /// A click on what is already selected goes to the object behind it, and after the last one to the first.
    private func behind() {
        let s = model.shown; if let o = model.selection.first, !passed.contains(o) { passed.append(o) };
        let gone = passed.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) },
            next = pick(start, without: gone).map(outer).flatMap { [.plane, .slab].contains(s[$0]?.kind) ? nil : $0 }
        ; if let next { model.selection = [next] } else { model.selection = Set(passed.prefix(1)); passed = [] }
    }
    override func rightMouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self); moved = false;
        roam(e, e.modifierFlags.contains(.shift) ? .pan : e.modifierFlags.contains(.option) ? .turn : .orbit)
    }
    override func rightMouseDragged(with e: NSEvent) { mouseDragged(with: e) }
    override func rightMouseUp(with e: NSEvent) {
        let click = !moved && held.isEmpty; stand(); drag = .none;
        if click { NSMenu.popUpContextMenu(menu(at: convert(e.locationInWindow, from: nil)), with: e, for: self) }
    }
    private final class Item: NSMenuItem {
        let run: () -> Void;
        init(_ t: String, _ r: @escaping () -> Void) {
            run = r; super.init(title: t, action: #selector(go), keyEquivalent: ""); target = self
        }; required init(coder: NSCoder) { fatalError() }; @objc func go() { run() }
    }
    /// Right-click without dragging: selects what is under the pointer and offers the usual actions.
    func menu(at p: CGPoint) -> NSMenu {
        let m = model, n = NSMenu(); m.run.showing = false;
        func add(_ t: String, _ f: @escaping () -> Void) { n.addItem(Item(t, f)) }
        if let id = pick(p).map(outer) ?? nil {
            if !m.selection.contains(id) { m.selection = [id] }
        } else {
            m.selection = []
        }
        if let o = m.primary {
            n.addItem(.sectionHeader(title: m.selection.count > 1 ? "\(m.selection.count) Objects" : o.name));
            add("Frame") { m.frame() }; if o.kind == .terrain { add("Edit Terrain") { m.open(.terrain) } };
            if o.kind == .mesh { add("Edit Mesh") { m.open(.mesh) } }; add("Edit Material") { m.open(.material) };
            n.addItem(.separator()); add("Drop to Ground") { m.toGround() }; add("Drop to Land") { m.toLand() };
            add("Duplicate") { m.duplicate(Xform(scale: V3(1, 1, 1)), times: 1) };
            if m.selection.count > 1 { add("Group") { m.group() } };
            if o.kind == .group { add("Ungroup") { m.ungroup() } }
            n.addItem(.separator()); add("Copy") { m.copy() }; add("Lock or Unlock") { m.lock() };
            add("Hide") { m.hide() }; add("Delete") { m.delete() }
        } else {
            add("Paste") { m.paste() }; add("Frame Everything") { m.frame(all: true) }; add("Show All") { m.showAll() };
            n.addItem(.separator()); add("Render") { m.render() }; add("Draw Render Area") { m.drawRegion() };
            add(m.guides ? "Hide Composition Grid" : "Show Composition Grid") { m.guides.toggle() }
        }
        return n
    }
    override func otherMouseDown(with e: NSEvent) {
        roam(e, .pan); moved = true
    }
    override func otherMouseDragged(with e: NSEvent) { mouseDragged(with: e) }
    override func otherMouseUp(with e: NSEvent) { drag = .none }
    override func scrollWheel(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), x = Float(e.scrollingDeltaX), y = Float(e.scrollingDeltaY),
            shift = e.modifierFlags.contains(.shift)
        ;
        // macOS turns the wheel sideways while Shift is down
        if !e.hasPreciseScrollingDeltas { zoom(max(-5, min(5, y == 0 ? x : y)) * 0.1, p); return }
        if e.modifierFlags.contains(.option) { zoom(y * 0.005, p); return }
        if model.viewKind.isOrtho || shift != Prefs.d.bool(forKey: "fingersPan") {
            model.pan(x, y, height: size.y, at: hold(p))
        } else if e.momentumPhase.isEmpty {
            model.orbit(x, y, around: hold(p))
        }
    }
    private func zoom(_ k: Float, _ p: CGPoint) { if k != 0 { model.zoom(k, toward: hold(p)) } }
    override func magnify(with e: NSEvent) {
        zoom(log(max(0.1, 1 + Float(e.magnification))), convert(e.locationInWindow, from: nil))
    }
    override func rotate(with e: NSEvent) {
        guard !model.viewKind.isOrtho else { return }
        model.orbit(e.rotation / 0.4, 0, around: hold(convert(e.locationInWindow, from: nil)))
    }
    /// Two taps with two fingers frame the object under the pointer. Two more go back.
    override func smartMagnify(with e: NSEvent) {
        let id = pick(convert(e.locationInWindow, from: nil)).map(outer);
        if framed != nil {
            framed = nil; model.back()
        } else if let id {
            framed = id; model.selection = [id]; model.frame()
        }
    }
    // MARK: walking
    /// The keys that walk while the right button is down: right, up and forward.
    private static let steps: [UInt16: V3] = [
        13: V3(0, 0, 1), 1: V3(0, 0, -1), 0: V3(-1, 0, 0), 2: V3(1, 0, 0), 14: V3(0, 1, 0), 12: V3(0, -1, 0),
    ]
    private func walks(_ e: NSEvent) -> Bool {
        switch drag {
        case .orbit, .turn: break;
        default: return false
        }; guard Self.steps[e.keyCode] != nil, !model.viewKind.isOrtho else { return false }; drag = .turn;
        moved = true;
        held.insert(e.keyCode); if walker != nil { return true }; stepped = Date();
        walker = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let me = self else { t.invalidate(); return };
            let now = Date(), dt = min(0.1, now.timeIntervalSince(me.stepped)); me.stepped = now;
            me.model.walk(
                me.held.compactMap { Self.steps[$0] }.reduce(.zero, +), Float(dt),
                fast: NSEvent.modifierFlags.contains(.shift))
        }; return true
    }
    private func stand() { held = []; walker?.invalidate(); walker = nil }
    override func keyUp(with e: NSEvent) {
        if held.remove(e.keyCode) == nil { super.keyUp(with: e) } else if held.isEmpty { stand() }
    }
    override func resignFirstResponder() -> Bool { stand(); return super.resignFirstResponder() }
    override func keyDown(with e: NSEvent) {
        if walks(e) { return };
        let big: Float = e.modifierFlags.contains(.shift) ? 10 : 1, v = model.view(1);
        var fwd = V3(v.forward.x, 0, v.forward.z), rt = V3(v.right.x, 0, v.right.z);
        if model.viewKind.isOrtho { fwd = v.up; rt = v.right };
        func axis(_ d: V3) -> V3 {
            let i = (0..<3).max { abs(d[$0]) < abs(d[$1]) }!; var o = V3.zero; o[i] = d[i] < 0 ? -1 : 1; return o
        }
        switch e.keyCode {
        case 51, 117: model.delete()
        case 123: model.move(-axis(rt) * big, live: true);
        case 124: model.move(axis(rt) * big, live: true);
        case 125: model.move(-axis(fwd) * big, live: true);
        case 126: model.move(axis(fwd) * big, live: true)
        case 119: model.toGround();
        case 116: model.move(V3(0, big, 0), live: true);
        case 121: model.move(V3(0, -big, 0), live: true);
        case 53: escape();
        case 49: model.play()
        case 48:
            let ids = model.shown.objects.filter { !$0.hidden }.map(\.id); guard !ids.isEmpty else { return };
            let i = model.selection.first.flatMap(ids.firstIndex(of:)) ?? -1;
            model.selection = [
                ids[(i + (e.modifierFlags.contains(.shift) ? ids.count - 1 : 1) + ids.count) % ids.count]
            ]
        case 18, 19, 20,
            21 where e.modifierFlags.contains(.option):
            let i = Int(e.keyCode) - 18; if e.modifierFlags.contains(.shift) { model.store(i) } else { model.recall(i) }
        default:
            guard e.modifierFlags.isDisjoint(with: [.command, .control, .option]) else {
                super.keyDown(with: e); return
            }
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "w": model.tool = .move;
            case "e": model.tool = .rotate;
            case "r": model.tool = .scale;
            case "f": model.frame(all: big > 1);
            case "g": model.guides.toggle();
            case "n": model.magnet.toggle(); model.note = Note(model.magnet ? "Magnet on" : "Magnet off")
            case "c": model.drawRegion();
            case "?": model.showKeys = true;
            default: super.keyDown(with: e)
            }
        }
    }
    /// Closes the nearest thing first.
    private func escape() {
        if model.drawingRegion {
            model.drawingRegion = false; model.region = nil; model.note = nil; drag = .none
        } else if model.run.showing {
            model.run.showing = false
        } else if model.region != nil {
            model.region = nil
        } else {
            model.selection = []
        }
    }
}

/// Outline curves for every kind of object, in the object's own unit box.
enum Wire {
    static func circle(_ r: Float, _ f: (Float, Float) -> V3) -> [V3] {
        (0...32).map {
            let a = Float($0) / 32 * 2 * .pi; return f(cos(a) * r, sin(a) * r)
        }
    }
    static let box: [[V3]] = {
        let q = [SIMD2<Float>(-0.5, -0.5), SIMD2(0.5, -0.5), SIMD2(0.5, 0.5), SIMD2(-0.5, 0.5), SIMD2(-0.5, -0.5)];
        return [q.map { V3($0.x, -0.5, $0.y) }, q.map { V3($0.x, 0.5, $0.y) }]
            + q.dropLast().map { [V3($0.x, -0.5, $0.y), V3($0.x, 0.5, $0.y)] }
    }()
    static func lines(_ o: Object, _ s: Scene, fine: Bool) -> [[V3]] {
        if o.showBox { return box }
        switch o.kind {
        case .sphere:
            return [circle(0.5) { V3($0, $1, 0) }, circle(0.5) { V3($0, 0, $1) }, circle(0.5) { V3(0, $0, $1) }]
        case .cylinder:
            return [circle(0.5) { V3($0, -0.5, $1) }, circle(0.5) { V3($0, 0.5, $1) }]
                + [0, 1, 2, 3].map { i -> [V3] in
                    let a = Float(i) * .pi / 2, x = cos(a) / 2, z = sin(a) / 2; return [V3(x, -0.5, z), V3(x, 0.5, z)]
                }
        case .cone:
            return [circle(0.5) { V3($0, -0.5, $1) }]
                + [0, 1, 2, 3].map { i -> [V3] in
                    let a = Float(i) * .pi / 2; return [V3(cos(a) / 2, -0.5, sin(a) / 2), V3(0, 0.5, 0)]
                }
        case .pyramid: return [box[0]] + box[0].dropLast().map { [$0, V3(0, 0.5, 0)] }
        case .torus:
            let t = o.torusRadius / 2, R = 0.5 - t;
            return [
                circle(0.5) { V3($0, 0, $1) }, circle(max(0, R - t)) { V3($0, 0, $1) }, circle(R) { V3($0, t, $1) },
                circle(R) { V3($0, -t, $1) },
            ]
        case .disc: return [circle(0.5) { V3($0, 0, $1) }]
        case .square: return [box[0].map { V3($0.x, 0, $0.z) }]
        case .terrain:
            guard let t = o.terrain else { return box }; let n = fine ? 32 : 16;
            func p(_ x: Int, _ y: Int) -> V3 {
                let u = Float(x) / Float(n), v = Float(y) / Float(n); return V3(u - 0.5, t.sample(u, v) - 0.5, v - 0.5)
            }; return (0...n).flatMap { i in [(0...n).map { p($0, i) }, (0...n).map { p(i, $0) }] }
        case .mesh:
            guard let m = o.mesh.flatMap({ s.meshes[$0] }) else { return box };
            let n = m.triangles.count / 3, step = max(1, n / (fine ? 1500 : 400));
            return stride(from: 0, to: n, by: step).map { t in
                let q = (0..<3).map { m.positions[Int(m.triangles[t * 3 + $0])] }; return q + [q[0]]
            }
        case .light:
            guard let k = o.light?.kind, k != .radial else {
                return [circle(0.5) { V3($0, $1, 0) }, circle(0.5) { V3($0, 0, $1) }, circle(0.5) { V3(0, $0, $1) }]
            }; if k == .squareParallel { return box };
            if k == .roundParallel { return lines(Object(.cylinder), s, fine: false) };
            return k == .spot
                ? [circle(0.5) { V3($0, -0.5, $1) }]
                    + box[0].dropLast().map { [normalize(V3($0.x, 0, $0.z)) * 0.5 + V3(0, -0.5, 0), V3(0, 0.5, 0)] }
                : [box[0]] + box[0].dropLast().map { [$0, V3(0, 0.5, 0)] }
        case .path: return [(0...80).map { s.pathPoint(o, Float($0) / 80).0 }]
        case .plane: return [box[0].map { V3($0.x * 400, 0, $0.z * 400) }]
        case .slab: return box.map { $0.map { V3($0.x * 400, $0.y, $0.z * 400) } }
        case .cube: return box
        case .group: return []
        }
    }
}
