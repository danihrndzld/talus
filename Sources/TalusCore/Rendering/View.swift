import Foundation
import simd

public enum Projection: UInt32 { case perspective, orthographic, panorama }
public struct View {
    public var pos: V3, right: V3, up: V3, forward: V3, scale: Float, projection: Projection
    public init(pos: V3, right: V3, up: V3, forward: V3, scale: Float, projection: Projection) {
        self.pos = pos
        self.right = right
        self.up = up
        self.forward = forward
        self.scale = scale
        self.projection = projection
    }
    public init(_ c: Camera, panorama: Bool = false) {
        let q = c.quat
        self.init(
            pos: c.v.pos, right: q.act(V3(1, 0, 0)), up: q.act(V3(0, 1, 0)), forward: q.act(V3(0, 0, 1)),
            scale: tan(max(1, min(175, c.v.fov)) * deg / 2), projection: panorama ? .panorama : .perspective)
    }
    /// Point in pixels, or nil when behind the camera.
    public func project(_ p: V3, _ size: SIMD2<Float>) -> SIMD2<Float>? {
        let d = p - pos, x = dot(d, right), y = dot(d, up), z = dot(d, forward), flat = projection == .orthographic
        if !flat && z < 0.05 { return nil }
        let k = flat ? scale : z * scale
        return SIMD2((x / (k * size.x / size.y) + 1) / 2 * size.x, (1 - y / k) / 2 * size.y)
    }
}
