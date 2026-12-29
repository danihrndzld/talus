import Foundation
import simd

/// How a viewpoint moves through the scene. The window decides around what; this file only does the maths.
extension CameraValues {
    private var turned: simd_quatf {
        var c = Camera()
        c.v = self
        return c.quat
    }
    /// The nearest that zooming comes to a point.
    public static let near: Float = 0.5

    /// Turns around a point by degrees, and keeps the point at the same place in the picture. Never goes down through `floor`.
    public mutating func orbit(yaw dy: Float, pitch dp: Float, around p: V3, floor: Float = -.infinity) {
        let tilted = moved(dy, dp, p)
        self = tilted.pos.y < min(floor, pos.y) ? moved(dy, 0, p) : tilted
    }
    private func moved(_ dy: Float, _ dp: Float, _ p: V3) -> CameraValues {
        var n = self
        n.yaw = (yaw + dy).remainder(dividingBy: 360)
        n.pitch = max(-89, min(89, pitch + dp))
        n.pos = p + (n.turned * turned.inverse).act(pos - p)
        return n
    }
    /// Moves toward a point, or away from it when `k` is negative. The point keeps its place in the picture.
    public mutating func zoom(_ k: Float, toward p: V3, floor: Float = -.infinity) {
        let gap = length(p - pos)
        guard gap > 0 else { return }
        let left = k > 0 ? max(min(gap, Self.near), gap * exp(-k)) : gap * exp(-k)
        let y = pos.y
        pos = p + (pos - p) * (left / gap)
        pos.y = max(pos.y, min(floor, y))
    }
    /// Slides the view by points of the screen, so what lies at `depth` stays under the pointer.
    public mutating func pan(_ d: SIMD2<Float>, depth: Float, height: Float, floor: Float = -.infinity) {
        let q = turned, k = 2 * tan(fov * deg / 2) * max(Self.near, depth) / max(1, height), y = pos.y
        pos -= (q.act(V3(1, 0, 0)) * d.x - q.act(V3(0, 1, 0)) * d.y) * k
        pos.y = max(pos.y, min(floor, y))
    }
    /// The height of the eyes above the land.
    public static let eyes: Float = 1.7

    /// Goes right, up and forward by the parts of `d`, with the eyes above the land.
    public mutating func walk(_ d: V3, land: Float?) {
        let q = turned
        pos += q.act(V3(d.x, 0, 0)) + V3(0, d.y, 0) + q.act(V3(0, 0, d.z))
        if let land { pos.y = max(pos.y, land + Self.eyes) }
    }
    /// How far one second of walking goes: farther when the land is far below.
    public static func pace(above land: Float) -> Float { max(8, min(400, land * 1.2)) }

    /// A viewpoint on the way to another one, turning the short way round.
    public func mixed(_ b: CameraValues, _ t: Float) -> CameraValues {
        guard t < 1 else { return b }
        var n = b
        n.pos = simd_mix(pos, b.pos, V3(repeating: t))
        n.yaw = yaw + (b.yaw - yaw).remainder(dividingBy: 360) * t
        n.pitch = pitch + (b.pitch - pitch) * t
        n.bank = bank + (b.bank - bank).remainder(dividingBy: 360) * t
        n.fov = fov + (b.fov - fov) * t
        return n
    }
}

/// The places you looked from, to go back to them and forward again.
public struct Trail<Place: Equatable> {
    private var back: [Place] = [], ahead: [Place] = []
    private let limit: Int
    public init(limit: Int = 20) { self.limit = limit }
    /// Remembers a place before the view leaves it.
    public mutating func leave(_ p: Place) {
        ahead = []
        guard back.last != p else { return }
        back = (back + [p]).suffix(limit)
    }
    /// Whether there is a different place to go back to.
    public func leadsBack(from p: Place) -> Bool { back.contains { $0 != p } }
    public func leadsForward(from p: Place) -> Bool { ahead.contains { $0 != p } }
    public mutating func goBack(from p: Place) -> Place? { Self.step(&back, &ahead, p) }
    public mutating func goForward(from p: Place) -> Place? { Self.step(&ahead, &back, p) }
    private static func step(_ a: inout [Place], _ b: inout [Place], _ p: Place) -> Place? {
        while a.last == p { a.removeLast() }
        guard let n = a.popLast() else { return nil }
        b.append(p)
        return n
    }
}
