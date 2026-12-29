import Foundation
import simd

/// Changes that touch several objects at once.
extension Scene {
    /// Keep an object where it is on screen while its parent changes.
    public mutating func reparent(_ id: UUID, to p: UUID?) {
        guard let i = index(id), p.map({ !descendants(id).contains($0) }) ?? true else { return }
        let w = worlds(), parent = p.flatMap { w[$0] } ?? matrix_identity_float4x4
        objects[i].xf = Xform(parent.inverse * w[id]!)
        objects[i].parent = p
    }
    @discardableResult public mutating func group(_ ids: Set<UUID>) -> UUID? {
        let tops = objects.filter { ids.contains($0.id) && !ids.holds($0.parent) }
        guard !tops.isEmpty else { return nil }
        let space = bounds(of: tops), number = objects.filter { $0.kind == .group }.count + 1
        let g = Object(.group, "Group \(number)", Xform(pos: (space.lo + space.hi) / 2, scale: V3(1, 1, 1)))
        objects.append(g)
        for t in tops { reparent(t.id, to: g.id) }
        return g.id
    }
    public mutating func ungroup(_ id: UUID) {
        guard let g = self[id], g.kind == .group else { return }
        for c in children(id) { reparent(c.id, to: g.parent) }
        objects.removeAll { $0.id == id }
    }
    /// Deletes objects and everything inside deleted groups. Children of other objects stay where they are.
    public mutating func delete(_ ids: Set<UUID>) {
        let gone = ids.reduce(into: ids) { if self[$1]?.kind == .group { $0.formUnion(descendants($1)) } }
        for o in objects where !gone.contains(o.id) && gone.holds(o.parent) { reparent(o.id, to: nil) }
        objects.removeAll { gone.contains($0.id) }
        timeline.tracks.removeAll { gone.holds($0.object) }
        for i in objects.indices {
            objects[i].target = gone.holds(objects[i].target) ? nil : objects[i].target
            objects[i].followPath = gone.holds(objects[i].followPath) ? nil : objects[i].followPath
        }
        camera.target = gone.holds(camera.target) ? nil : camera.target
        camera.parent = gone.holds(camera.parent) ? nil : camera.parent
        camera.followPath = gone.holds(camera.followPath) ? nil : camera.followPath
        let used = Set(objects.compactMap(\.mesh))
        meshes = meshes.filter { used.contains($0.key) }
    }
    /// Copies objects with their children, offset by one step; used by Duplicate, Replicate and Paste.
    @discardableResult public mutating func copy(
        _ src: [Object], step: Xform = Xform(scale: V3(1, 1, 1)), times: Int = 1
    ) -> Set<UUID> {
        var last = Set<UUID>()
        for k in 1...max(1, times) {
            let new = Dictionary(uniqueKeysWithValues: src.map { ($0.id, UUID()) })
            last = []
            for o in src {
                var n = o
                n.id = new[o.id]!
                n.target = o.target.map { new[$0] ?? $0 }
                n.followPath = o.followPath.map { new[$0] ?? $0 }
                if let p = o.parent.flatMap({ new[$0] }) {
                    n.parent = p
                } else {
                    n.xf.advance(by: step, Float(k))
                    if index(n.parent) == nil { n.parent = nil }
                    last.insert(n.id)
                }
                objects.append(n)
            }
        }
        return last
    }
    public mutating func merge(_ o: Scene) {
        objects += o.objects.filter { index($0.id) == nil }
        meshes.merge(o.meshes) { mine, _ in mine }
        let have = Set(pictures.map(\.id)), tracks = Set(timeline.tracks.map(\.id))
        pictures += o.pictures.filter { !have.contains($0.id) }
        timeline.tracks += o.timeline.tracks.filter { $0.object != nil && !tracks.contains($0.id) }
    }
}
extension Set<UUID> {
    fileprivate func holds(_ id: UUID?) -> Bool { id.map(contains) ?? false }
}
extension Xform {
    fileprivate mutating func advance(by step: Xform, _ k: Float) {
        pos += step.pos * k
        rot += step.rot * k
        for i in 0..<3 { scale[i] *= pow(step.scale[i], k) }
    }
}
