import Foundation
import simd

public typealias V3 = SIMD3<Float>
public let deg = Float.pi / 180

// MARK: transforms
public struct Xform: Codable, Equatable {
    public var pos = V3(0, 0, 0), rot = V3(0, 0, 0), scale = V3(20, 20, 20)
    public init(pos: V3 = V3(0, 0, 0), rot: V3 = V3(0, 0, 0), scale: V3 = V3(20, 20, 20)) {
        self.pos = pos; self.rot = rot; self.scale = scale
    }
    public var quat: simd_quatf {
        simd_quatf(angle: rot.y * deg, axis: V3(0, 1, 0)) * simd_quatf(angle: rot.x * deg, axis: V3(1, 0, 0))
            * simd_quatf(angle: rot.z * deg, axis: V3(0, 0, 1))
    }
    public var matrix: float4x4 {
        var m = float4x4(quat)
        for i in 0..<3 { m[i] *= scale[i] }
        m[3] = SIMD4(pos, 1); return m
    }
    /// Nearest translate/rotate/scale; shear is dropped.
    public init(_ m: float4x4) {
        var c = [V3(m[0].x, m[0].y, m[0].z), V3(m[1].x, m[1].y, m[1].z), V3(m[2].x, m[2].y, m[2].z)]
        var s = V3(length(c[0]), length(c[1]), length(c[2]))
        if dot(cross(c[0], c[1]), c[2]) < 0 { s.x = -s.x }
        for i in 0..<3 { c[i] /= abs(s[i]) < 1e-9 ? 1 : s[i] }
        let x = asin(max(-1, min(1, -c[2].y)))
        let gimbal = abs(c[2].y) > 0.99999
        rot = V3(x, gimbal ? atan2(-c[0].z, c[0].x) : atan2(c[2].x, c[2].z), gimbal ? 0 : atan2(c[0].y, c[1].y)) / deg
        pos = V3(m[3].x, m[3].y, m[3].z); scale = s
    }
}
public extension float4x4 {
    func point(_ p: V3) -> V3 { let r = self * SIMD4(p, 1); return V3(r.x, r.y, r.z) }
    func dir(_ p: V3) -> V3 { let r = self * SIMD4(p, 0); return V3(r.x, r.y, r.z) }
}
