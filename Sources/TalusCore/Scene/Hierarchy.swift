import Foundation
import simd

/// Groups and what they hold.
extension Scene {
    public func children(_ id: UUID) -> [Object] { objects.filter { $0.parent == id } }
    /// The object itself, its children, their children…
    public func descendants(_ id: UUID) -> Set<UUID> {
        var out = Set([id]), before = 0
        while out.count > before {
            before = out.count
            for o in objects { if let p = o.parent, out.contains(p) { out.insert(o.id) } }
        }
        return out
    }
    /// Damaged files can hold parent loops, repeated IDs, missing parents or endless nesting. Any of them could make `bounds` recurse forever, some only after a merge.
    mutating func untangle() {
        var known = Set<UUID>(), up: [UUID: UUID] = [:]
        for i in objects.indices where !known.insert(objects[i].id).inserted { objects[i].id = UUID() }
        for i in objects.indices {
            if let p = objects[i].parent, !known.contains(p) { objects[i].parent = nil }
            up[objects[i].id] = objects[i].parent
        }
        for i in objects.indices where !reachesTop(from: objects[i].id, up) {
            objects[i].parent = nil
            up[objects[i].id] = nil
        }
    }
    private func reachesTop(from id: UUID, _ up: [UUID: UUID]) -> Bool {
        var seen = Set([id]), next = up[id]
        while let p = next {
            if seen.count > 128 || !seen.insert(p).inserted { return false }
            next = up[p]
        }
        return true
    }
    /// World matrices for every object. Parent cycles in damaged files resolve to identity instead of recursing.
    public func worlds() -> [UUID: float4x4] {
        let byID = Dictionary(objects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [UUID: float4x4] = [:]
        func world(_ o: Object, _ depth: Int) -> float4x4 {
            if let m = out[o.id] { return m }
            var m = o.xf.matrix
            if let p = o.parent.flatMap({ byID[$0] }), depth < 64 { m = o.inherited(world(p, depth + 1)) * m }
            out[o.id] = m
            return m
        }
        for o in objects { _ = world(o, 0) }
        return out
    }
    public func bounds(_ o: Object, _ worlds: [UUID: float4x4]) -> (V3, V3) {
        guard let m = worlds[o.id] else { return (.zero, .zero) }
        switch o.kind {
        case .group:
            let parts = objects.filter { $0.parent == o.id && $0.kind != .plane }.map { bounds($0, worlds) }
            return parts.isEmpty ? (m.point(.zero), m.point(.zero)) : parts.reduce(emptyBox, union)
        case .path: return o.points.map { (m.point($0), m.point($0)) }.reduce(emptyBox, union)
        default:
            let e = o.halfSize, c = m.point(.zero)
            let r = abs(m.dir(V3(e.x, 0, 0))) + abs(m.dir(V3(0, e.y, 0))) + abs(m.dir(V3(0, 0, e.z)))
            return (c - r, c + r)
        }
    }
    /// The space that these objects fill together.
    func bounds(of list: [Object]) -> Box {
        let w = worlds()
        return list.map { bounds($0, w) }.reduce(emptyBox, union)
    }
}
extension Object {
    /// The part of its parent's place, turn and size that this object follows.
    fileprivate func inherited(_ parent: float4x4) -> float4x4 {
        if inheritMove && inheritRotate && inheritScale { return parent }
        var x = Xform(parent)
        if !inheritMove { x.pos = .zero }
        if !inheritRotate { x.rot = .zero }
        if !inheritScale { x.scale = V3(1, 1, 1) }
        return x.matrix
    }
    fileprivate var halfSize: V3 {
        switch kind {
        case .plane: .zero
        case .disc, .square: V3(0.5, 0, 0.5)
        case .torus: V3(0.5, torusRadius / 2, 0.5)
        default: V3(0.5, 0.5, 0.5)
        }
    }
}
