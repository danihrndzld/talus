import Foundation
import simd

public struct CameraValues: Codable, Equatable {
    public var pos = V3(0, 14, -90), yaw: Float = 0, pitch: Float = -4, bank: Float = 0, fov: Float = 50,
        panX: Float = 0, panY: Float = 0, zoom: Float = 1
    ; public init() {}
    /// Keeps the field of view of a file within what the renderer draws.
    mutating func limit() { fov = max(1, min(175, fov)) }
}
public struct Camera: Codable, Equatable {
    public var v = CameraValues(), target: UUID? = nil, parent: UUID? = nil, followPath: UUID? = nil,
        pathPosition: Float = 0, travel = false
    ; public init() {}
    public var quat: simd_quatf {
        simd_quatf(angle: v.yaw * deg, axis: V3(0, 1, 0)) * simd_quatf(angle: -v.pitch * deg, axis: V3(1, 0, 0))
            * simd_quatf(angle: v.bank * deg, axis: V3(0, 0, 1))
    }
    public mutating func look(at p: V3) {
        let d = p - v.pos; guard length(d) > 1e-4 else { return }; v.yaw = atan2(d.x, d.z) / deg;
        v.pitch = atan2(d.y, length(SIMD2(d.x, d.z))) / deg
    }
}
