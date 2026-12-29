import Foundation
import simd

/// Paths to follow, and targets to look at.
public extension Scene {
    /// A place on a path and the direction there, with u from 0 to 1.
    func pathPoint(_ p: Object, _ u: Float) -> (V3, V3) {
        let n = p.points.count
        guard n > 1 else { return (p.points.first ?? .zero, V3(0, 0, 1)) }
        let segments = p.closed ? n : n - 1
        let x = (p.closed ? u - floor(u) : max(0, min(1, u))) * Float(segments), i = min(Int(x), segments - 1)
        func corner(_ k: Int) -> V3 { p.points[p.closed ? ((k % n) + n) % n : max(0, min(n - 1, k))] }
        let a = corner(i - 1), b = corner(i), c = corner(i + 1), d = corner(i + 2)
        func curve(_ t: Float) -> V3 {
            V3(catmull(a.x, b.x, c.x, d.x, t), catmull(a.y, b.y, c.y, d.y, t), catmull(a.z, b.z, c.z, d.z, t))
        }
        let t = x - Float(i), e: Float = 0.01, ahead = curve(min(1, t + e)) - curve(max(0, t - e))
        return (curve(t), length(ahead) > 1e-6 ? normalize(ahead) : V3(0, 0, 1))
    }
    mutating func resolveConstraints() {
        followPaths()
        let w = worlds()
        aimAtTargets(w)
        resolveCamera(w)
    }
    private mutating func followPaths() {
        let w = worlds()
        for i in objects.indices {
            guard let p = objects[i].followPath.flatMap({ self[$0] }), let path = w[p.id] else { continue }
            let (point, direction) = pathPoint(p, objects[i].pathPosition)
            let parent = objects[i].parent.flatMap { w[$0] }?.inverse ?? matrix_identity_float4x4
            objects[i].xf.pos = parent.point(path.point(point))
            if objects[i].alignToPath { objects[i].xf.rot = facing(normalize(path.dir(direction))) }
        }
    }
    private mutating func aimAtTargets(_ w: [UUID: float4x4]) {
        for i in objects.indices {
            guard let target = objects[i].target.flatMap({ w[$0] }), let me = w[objects[i].id] else { continue }
            let d = target.point(.zero) - me.point(.zero)
            guard length(d) > 1e-4 else { continue }
            // lights shine down, everything else looks ahead
            let isLight = objects[i].kind == .light
            objects[i].xf.rot = isLight ? shining(normalize(d)) : facing(normalize(d))
        }
    }
    private mutating func resolveCamera(_ w: [UUID: float4x4]) {
        if let p = camera.followPath.flatMap({ self[$0] }), let path = w[p.id] {
            camera.v.pos = path.point(pathPoint(p, camera.pathPosition).0)
        }
        if let parent = camera.parent.flatMap({ w[$0] }) { camera.v.pos += parent.point(.zero) }
        if let target = camera.target.flatMap({ w[$0] }) { camera.look(at: target.point(.zero)) }
    }
    private func facing(_ d: V3) -> V3 { V3(-atan2(d.y, length(SIMD2(d.x, d.z))) / deg, atan2(d.x, d.z) / deg, 0) }
    private func shining(_ d: V3) -> V3 { Xform(float4x4(simd_quatf(from: V3(0, -1, 0), to: d))).rot }

    /// Turn an object's keyed positions into an editable path it then follows.
    mutating func convertMotionToPath(_ id: UUID) -> UUID? {
        guard let track = timeline.track(.transform, of: id), case .object(var k) = timeline.tracks[track].keys,
            k.count > 1, let i = index(id)
        else { return nil }
        let parent = objects[i].parent.flatMap { worlds()[$0] } ?? matrix_identity_float4x4
        var p = Object(.path, objects[i].name + " Path", Xform(scale: V3(1, 1, 1)))
        p.points = k.map { parent.point($0.v.xf.pos) }
        p.closed = objects[i].loop == .circular
        for j in k.indices { k[j].v.pathPosition = Float(j) / Float(k.count - 1) }
        timeline.tracks[track].keys = .object(k)
        objects[i].followPath = p.id
        objects.append(p)
        return p.id
    }
}
