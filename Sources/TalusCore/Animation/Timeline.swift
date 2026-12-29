import Foundation
import simd

public struct Timeline: Codable, Equatable {
    public var duration: Double = 6, fps = 30, tracks: [Track] = []
    public init() {}

    func track(_ kind: TrackKind, of id: UUID?) -> Int? {
        tracks.firstIndex { $0.object == id && $0.keys.kind == kind }
    }
    /// The key at or before t, and how far t is from it towards the next one (0...1).
    private static func place<T>(_ keys: [Key<T>], _ t: Double) -> (i: Int, x: Float)? {
        guard let first = keys.first, let last = keys.last else { return nil }
        if t <= first.t || keys.count == 1 { return (0, 0) }
        if t >= last.t { return (keys.count - 1, 0) }
        let i = keys.lastIndex { $0.t <= t }!
        return (i, Float((t - keys[i].t) / max(keys[i + 1].t - keys[i].t, 1e-9)))
    }
    static func eval<T>(_ keys: [Key<T>], _ t: Double, smooth: Bool, closed: Bool = false) -> T? {
        guard let (i, x) = place(keys, t) else { return nil }
        if x == 0 { return keys[i].v }
        let a = keys[i].v, b = keys[i + 1].v, n = keys.count
        if !smooth || n < 3 { return blend(a, b, x) }
        let before = i > 0 ? keys[i - 1].v : closed ? keys[n - 2].v : a
        let after = i + 2 < n ? keys[i + 2].v : closed ? keys[1].v : b
        return combine([before, a, b, after], catmullWeights(x))
    }
    static func terrain(_ keys: [Key<Terrain>], _ t: Double) -> Terrain? {
        guard let (i, x) = place(keys, t) else { return nil }
        var a = keys[i].v
        if x == 0 { return a }
        let b = keys[i + 1].v.n == a.n ? keys[i + 1].v : keys[i + 1].v.resized(a.n)
        for j in a.h.indices { a.h[j] += (b.h[j] - a.h[j]) * x }
        a.clipLow += (b.clipLow - a.clipLow) * x
        a.clipHigh += (b.clipHigh - a.clipHigh) * x
        return a
    }
    /// Time to read the keys at, once the animation has passed the last one.
    static func wrap(_ t: Double, _ keys: [Double], _ m: LoopMode) -> Double {
        guard m != .once, let a = keys.first, let b = keys.last, b > a, t > b else { return t }
        let length = b - a, turns = (t - a) / length
        guard m == .pendulum else { return a + length * turns.truncatingRemainder(dividingBy: 1) }
        let q = turns.truncatingRemainder(dividingBy: 2)
        return a + length * (q > 1 ? 2 - q : q)
    }
    /// Time to read a track at: its curve first, then its loop.
    func time(_ t: Double, for track: Track, _ loop: LoopMode) -> Double {
        let straight = track.curve == timeCurves[0].1, share = Float(t / max(duration, 1e-6))
        let mapped = straight ? t : Double(curveValue(track.curve, share)) * duration
        return Self.wrap(mapped, track.keys.times, loop)
    }
}
public extension Scene {
    /// Record the current state of one property group as a key at time t.
    mutating func key(_ kind: TrackKind, _ id: UUID?, at t: Double) {
        guard let now = snapshot(kind, id, t) else { return }
        if let i = timeline.track(kind, of: id) {
            timeline.tracks[i].keys.add(now, gap: 0.5 / Double(timeline.fps))
        } else {
            timeline.tracks.append(Track(object: id, keys: now))
        }
    }
    private func snapshot(_ kind: TrackKind, _ id: UUID?, _ t: Double) -> TrackKeys? {
        let o = id.flatMap { self[$0] }
        return switch kind {
        case .transform: o.map { .object([Key(t: t, v: ObjectValues($0))]) }
        case .material: o.map { .material([Key(t: t, v: $0.material.v)]) }
        case .light: (o?.light).map { .light([Key(t: t, v: $0.v)]) }
        case .terrain: (o?.terrain).map { .terrain([Key(t: t, v: $0)]) }
        case .camera: .camera([Key(t: t, v: camera.v)])
        case .sky: .sky([Key(t: t, v: sky.v)])
        }
    }
    /// Scene as it looks at time t: keyed values, then paths, links and tracking.
    func at(_ t: Double) -> Scene {
        var s = self
        for track in timeline.tracks { s.play(track, t) }
        if camera.travel { s.camera.pathPosition = Float(t / max(timeline.duration, 1e-6)) }
        s.resolveConstraints()
        return s
    }
    private mutating func play(_ track: Track, _ t: Double) {
        guard let id = track.object else { return playScene(track.keys, timeline.time(t, for: track, .once)) }
        guard let i = index(id) else { return }
        play(track.keys, on: i, timeline.time(t, for: track, objects[i].loop))
    }
    private mutating func playScene(_ keys: TrackKeys, _ t: Double) {
        switch keys {
        case .camera(let k): camera.v = Timeline.eval(k, t, smooth: true) ?? camera.v
        case .sky(let k): sky.v = Timeline.eval(k, t, smooth: true) ?? sky.v
        default: break
        }
    }
    private mutating func play(_ keys: TrackKeys, on i: Int, _ t: Double) {
        switch keys {
        case .object(let k):
            Timeline.eval(k, t, smooth: true, closed: objects[i].loop == .circular).map { place($0, on: i) }
        case .material(let k): objects[i].material.v = Timeline.eval(k, t, smooth: false) ?? objects[i].material.v
        case .light(let k): Timeline.eval(k, t, smooth: false).map { objects[i].light?.v = $0 }
        case .terrain(let k): objects[i].terrain = Timeline.terrain(k, t) ?? objects[i].terrain
        case .camera, .sky: playScene(keys, t)
        }
    }
    private mutating func place(_ v: ObjectValues, on i: Int) {
        objects[i].xf = v.xf
        objects[i].pathPosition = v.pathPosition
        if objects[i].kind == .torus { objects[i].torusRadius = v.torusRadius }
        // a terrain track holds its own clipping
        if timeline.track(.terrain, of: objects[i].id) == nil {
            objects[i].terrain?.clipLow = v.clipLow
            objects[i].terrain?.clipHigh = v.clipHigh
        }
    }
}
