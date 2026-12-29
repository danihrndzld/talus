import Foundation
import simd

/// Blocks made only of floats can be interpolated as raw memory, so one keyframe type covers every property group.
func blend<T>(_ a: T, _ b: T, _ t: Float) -> T { combine([a, b], [1 - t, t]) }
func combine<T>(_ v: [T], _ w: [Float]) -> T {
    precondition(_isPOD(T.self) && MemoryLayout<T>.size % 4 == 0); var out = v[0]
    withUnsafeMutableBytes(of: &out) { o in
        let f = o.bindMemory(to: Float.self); for i in f.indices { f[i] = 0 }
        for (x, k) in zip(v, w) {
            withUnsafeBytes(of: x) {
                let g = $0.bindMemory(to: Float.self); for i in f.indices where g[i].isFinite { f[i] += g[i] * k }
            }
        }
    }
    return out
}
public struct Key<T: Codable & Equatable>: Codable, Equatable {
    public var t: Double, v: T; public init(t: Double, v: T) { self.t = t; self.v = v }
}
public struct ObjectValues: Codable, Equatable {
    public var xf = Xform(), pathPosition: Float = 0, torusRadius: Float = 0, clipLow: Float = 0, clipHigh: Float = 1
}
public enum TrackKeys: Codable, Equatable {
    case object([Key<ObjectValues>]), material([Key<MaterialValues>]), light([Key<LightValues>]), terrain(
        [Key<Terrain>]), camera([Key<CameraValues>]), sky([Key<SkyValues>])
    public var times: [Double] {
        switch self {
        case .object(let k): k.map(\.t);
        case .material(let k): k.map(\.t);
        case .light(let k): k.map(\.t);
        case .terrain(let k): k.map(\.t);
        case .camera(let k): k.map(\.t);
        case .sky(let k): k.map(\.t)
        }
    }
    public var label: String {
        switch self {
        case .object: "Transform";
        case .material: "Material";
        case .light: "Light";
        case .terrain: "Terrain";
        case .camera: "Camera";
        case .sky: "Sky"
        }
    }
    public mutating func move(_ i: Int, to t: Double) {
        func f<T>(_ k: [Key<T>]) -> [Key<T>] {
            var k = k; if k.indices.contains(i) { k[i].t = max(0, t); k.sort { $0.t < $1.t } }; return k
        };
        apply(f) {
            f($0)
        } b: {
            f($0)
        } c: {
            f($0)
        } d: {
            f($0)
        } e: {
            f($0)
        }
    }
    public mutating func remove(_ i: Int) {
        func f<T>(_ k: [Key<T>]) -> [Key<T>] { var k = k; if k.indices.contains(i) { k.remove(at: i) }; return k };
        apply(f) {
            f($0)
        } b: {
            f($0)
        } c: {
            f($0)
        } d: {
            f($0)
        } e: {
            f($0)
        }
    }
    public mutating func scale(_ s: Double) {
        func f<T>(_ k: [Key<T>]) -> [Key<T>] { k.map { Key(t: $0.t * s, v: $0.v) } };
        apply(f) {
            f($0)
        } b: {
            f($0)
        } c: {
            f($0)
        } d: {
            f($0)
        } e: {
            f($0)
        }
    }
    private mutating func apply(
        _ o: ([Key<ObjectValues>]) -> [Key<ObjectValues>], a: ([Key<MaterialValues>]) -> [Key<MaterialValues>],
        b: ([Key<LightValues>]) -> [Key<LightValues>], c: ([Key<Terrain>]) -> [Key<Terrain>],
        d: ([Key<CameraValues>]) -> [Key<CameraValues>], e: ([Key<SkyValues>]) -> [Key<SkyValues>]
    ) {
        switch self {
        case .object(let k): self = .object(o(k));
        case .material(let k): self = .material(a(k));
        case .light(let k): self = .light(b(k));
        case .terrain(let k): self = .terrain(c(k));
        case .camera(let k): self = .camera(d(k));
        case .sky(let k): self = .sky(e(k))
        }
    }
}
public struct Track: Codable, Equatable, Identifiable {
    public var id: UUID, object: UUID?, keys: TrackKeys
    public init(object: UUID?, keys: TrackKeys) { id = UUID(); self.object = object; self.keys = keys }
    /// Time map: evenly spaced outputs (0...1) over the animation; a straight ramp leaves time unchanged.
    public var curve: [Float] = [0, 0.25, 0.5, 0.75, 1]
}
public let timeCurves: [(String, [Float])] = [
    ("Linear", [0, 0.25, 0.5, 0.75, 1]), ("Ease In", [0, 0.06, 0.25, 0.56, 1]), ("Ease Out", [0, 0.44, 0.75, 0.94, 1]),
    ("Ease Both", [0, 0.1, 0.5, 0.9, 1]), ("Hold", [0, 0, 0, 0, 0]), ("Reverse", [1, 0.75, 0.5, 0.25, 0]),
    ("There and Back", [0, 0.5, 1, 0.5, 0]),
]

public func curveValue(_ c: [Float], _ x: Float) -> Float {
    guard c.count > 1 else { return x };
    let q = max(0, min(1, x)) * Float(c.count - 1), i = min(Int(q), c.count - 2), t = q - Float(i);
    func p(_ k: Int) -> Float { c[max(0, min(c.count - 1, k))] }
    return max(0, min(1, catmull(p(i - 1), p(i), p(i + 1), p(i + 2), t)))
}
func catmull(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ t: Float) -> Float {
    b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
}

public struct Timeline: Codable, Equatable {
    public var duration: Double = 6, fps = 30, tracks: [Track] = []
    public init() {}
    static func eval<T>(_ keys: [Key<T>], _ t: Double, smooth: Bool, closed: Bool = false) -> T? {
        guard let f = keys.first, let l = keys.last else { return nil }; if t <= f.t || keys.count == 1 { return f.v };
        if t >= l.t { return l.v }
        let i = keys.lastIndex { $0.t <= t }!, a = keys[i], b = keys[i + 1],
            x = Float((t - a.t) / max(b.t - a.t, 1e-9))
        ; if !smooth || keys.count < 3 { return blend(a.v, b.v, x) }
        let n = keys.count, p = i > 0 ? keys[i - 1] : closed ? keys[n - 2] : a,
            q = i + 2 < n ? keys[i + 2] : closed ? keys[1] : b, x2 = x * x, x3 = x2 * x
        return combine(
            [p.v, a.v, b.v, q.v],
            [(-x + 2 * x2 - x3) / 2, (2 - 5 * x2 + 3 * x3) / 2, (x + 4 * x2 - 3 * x3) / 2, (x3 - x2) / 2])
    }
    static func wrap(_ t: Double, _ keys: [Double], _ m: LoopMode) -> Double {
        guard m != .once, let a = keys.first, let b = keys.last, b > a, t > b else { return t };
        let L = b - a, p = (t - a) / L;
        if m == .pendulum { let q = p.truncatingRemainder(dividingBy: 2); return a + L * (q > 1 ? 2 - q : q) };
        return a + L * p.truncatingRemainder(dividingBy: 1)
    }
    static func terrain(_ k: [Key<Terrain>], _ t: Double) -> Terrain? {
        guard let f = k.first, let l = k.last else { return nil }; if t <= f.t || k.count == 1 { return f.v };
        if t >= l.t { return l.v }
        let i = k.lastIndex { $0.t <= t }!, a = k[i].v, x = Float((t - k[i].t) / max(k[i + 1].t - k[i].t, 1e-9));
        var b = k[i + 1].v; if b.n != a.n { b = b.resized(a.n) }
        var o = a; for j in o.h.indices { o.h[j] += (b.h[j] - o.h[j]) * x }; o.clipLow += (b.clipLow - o.clipLow) * x;
        o.clipHigh += (b.clipHigh - o.clipHigh) * x; return o
    }
}
public extension Scene {
    /// Record the current state of one property group as a key at time t.
    mutating func key(_ kind: String, _ id: UUID?, at t: Double) {
        func put<T>(_ k: [Key<T>], _ v: T) -> [Key<T>] {
            var k = k.filter { abs($0.t - t) > 0.5 / Double(timeline.fps) }; k.append(Key(t: t, v: v));
            return k.sorted { $0.t < $1.t }
        }
        let i = timeline.tracks.firstIndex { $0.object == id && $0.keys.label == kind },
            old = i.map { timeline.tracks[$0].keys }
        ; var new: TrackKeys?
        let o = id.flatMap { self[$0] }
        switch kind {
        case "Transform":
            if let o {
                var k: [Key<ObjectValues>] = []; if case .object(let q)? = old { k = q };
                new = .object(
                    put(
                        k,
                        ObjectValues(
                            xf: o.xf, pathPosition: o.pathPosition, torusRadius: o.torusRadius,
                            clipLow: o.terrain?.clipLow ?? 0, clipHigh: o.terrain?.clipHigh ?? 1)))
            }
        case "Material":
            if let o {
                var k: [Key<MaterialValues>] = []; if case .material(let q)? = old { k = q };
                new = .material(put(k, o.material.v))
            }
        case "Light":
            if let l = o?.light {
                var k: [Key<LightValues>] = []; if case .light(let q)? = old { k = q }; new = .light(put(k, l.v))
            }
        case "Terrain":
            if let v = o?.terrain {
                var k: [Key<Terrain>] = []; if case .terrain(let q)? = old { k = q }; new = .terrain(put(k, v))
            }
        case "Camera":
            var k: [Key<CameraValues>] = []; if case .camera(let q)? = old { k = q }; new = .camera(put(k, camera.v))
        case "Sky": var k: [Key<SkyValues>] = []; if case .sky(let q)? = old { k = q }; new = .sky(put(k, sky.v))
        default: break
        }
        guard let new else { return };
        if let i { timeline.tracks[i].keys = new } else { timeline.tracks.append(Track(object: id, keys: new)) }
    }
    /// Scene as it looks at time t: keyed values, then paths, links and tracking.
    func at(_ t: Double) -> Scene {
        var s = self
        for tr in timeline.tracks {
            let i = index(tr.object); if tr.object != nil && i == nil { continue };
            let mode = i.map { objects[$0].loop } ?? .once
            let m = Double(curveValue(tr.curve, Float(t / max(timeline.duration, 1e-6)))) * timeline.duration;
            let T = Timeline.wrap(tr.curve == timeCurves[0].1 ? t : m, tr.keys.times, mode)
            switch tr.keys {
            case .object(let k):
                if let i, let v = Timeline.eval(k, T, smooth: true, closed: mode == .circular) {
                    s.objects[i].xf = v.xf; s.objects[i].pathPosition = v.pathPosition;
                    if objects[i].kind == .torus { s.objects[i].torusRadius = v.torusRadius };
                    if !timeline.tracks.contains(where: { $0.object == tr.object && $0.keys.label == "Terrain" }) {
                        s.objects[i].terrain?.clipLow = v.clipLow; s.objects[i].terrain?.clipHigh = v.clipHigh
                    }
                }
            case .material(let k): if let i, let v = Timeline.eval(k, T, smooth: false) { s.objects[i].material.v = v }
            case .light(let k): if let i, let v = Timeline.eval(k, T, smooth: false) { s.objects[i].light?.v = v }
            case .terrain(let k): if let i, let v = Timeline.terrain(k, T) { s.objects[i].terrain = v }
            case .camera(let k): if let v = Timeline.eval(k, T, smooth: true) { s.camera.v = v }
            case .sky(let k): if let v = Timeline.eval(k, T, smooth: true) { s.sky.v = v }
            }
        }
        if camera.travel { s.camera.pathPosition = Float(t / max(timeline.duration, 1e-6)) }; s.resolveConstraints();
        return s
    }
    func pathPoint(_ p: Object, _ u: Float) -> (V3, V3) {
        let n = p.points.count; guard n > 1 else { return (p.points.first ?? .zero, V3(0, 0, 1)) };
        let segs = p.closed ? n : n - 1, x = (p.closed ? u - floor(u) : max(0, min(1, u))) * Float(segs),
            i = min(Int(x), segs - 1)
        func q(_ k: Int) -> V3 { p.closed ? p.points[((k % n) + n) % n] : p.points[max(0, min(n - 1, k))] }
        func c(_ t: Float) -> V3 {
            let a = q(i - 1), b = q(i), c = q(i + 1), d = q(i + 2);
            return V3(catmull(a.x, b.x, c.x, d.x, t), catmull(a.y, b.y, c.y, d.y, t), catmull(a.z, b.z, c.z, d.z, t))
        }
        let t = x - Float(i), e: Float = 0.01, d = c(min(1, t + e)) - c(max(0, t - e));
        return (c(t), length(d) > 1e-6 ? normalize(d) : V3(0, 0, 1))
    }
    mutating func resolveConstraints() {
        func aim(_ d: V3) -> V3 { V3(-atan2(d.y, length(SIMD2(d.x, d.z))) / deg, atan2(d.x, d.z) / deg, 0) }
        var w = worlds()
        for i in objects.indices {
            if let p = objects[i].followPath.flatMap({ self[$0] }), let pm = w[p.id] {
                let (pt, dir) = pathPoint(p, objects[i].pathPosition),
                    inv = objects[i].parent.flatMap { w[$0] }?.inverse ?? matrix_identity_float4x4
                objects[i].xf.pos = inv.point(pm.point(pt));
                if objects[i].alignToPath { objects[i].xf.rot = aim(normalize(pm.dir(dir))) }
            }
        }
        w = worlds()
        for i in objects.indices {
            if let t = objects[i].target, let tm = w[t], let m = w[objects[i].id] {
                let d = tm.point(.zero) - m.point(.zero);
                if length(d) > 1e-4 {
                    var a = aim(normalize(d));
                    if objects[i].kind == .light {
                        let q = simd_quatf(from: V3(0, -1, 0), to: normalize(d)); a = Xform(float4x4(q)).rot
                    }
                    objects[i].xf.rot = a
                }
            }
        }
        if let p = camera.followPath.flatMap({ self[$0] }), let pm = w[p.id] {
            camera.v.pos = pm.point(pathPoint(p, camera.pathPosition).0)
        }
        if let p = camera.parent, let pm = w[p] { camera.v.pos += pm.point(.zero) }
        if let t = camera.target, let tm = w[t] { camera.look(at: tm.point(.zero)) }
    }
    /// Turn an object's keyed positions into an editable path it then follows.
    mutating func convertMotionToPath(_ id: UUID) -> UUID? {
        guard let ti = timeline.tracks.firstIndex(where: { $0.object == id && $0.keys.label == "Transform" }),
            case .object(var k) = timeline.tracks[ti].keys, k.count > 1, let i = index(id)
        else { return nil }
        var p = Object(.path, objects[i].name + " Path", Xform(scale: V3(1, 1, 1)));
        let pm = objects[i].parent.flatMap { worlds()[$0] } ?? matrix_identity_float4x4;
        p.points = k.map { pm.point($0.v.xf.pos) }; p.closed = objects[i].loop == .circular
        for j in k.indices { k[j].v.pathPosition = Float(j) / Float(k.count - 1) };
        timeline.tracks[ti].keys = .object(k); objects[i].followPath = p.id; objects.append(p); return p.id
    }
}
