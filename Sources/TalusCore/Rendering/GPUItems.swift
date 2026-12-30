import Foundation
import simd

/// Solids that cut each other become one item for the ray tracer; everything else is an item of its own.
extension GPUScene {
    private struct Solid {
        var parts: [SIMD4<UInt32>] = [], box = emptyBox, members = Set<UUID>()
        /// The first positive shape gives its material to the holes that do not bring their own.
        var material: UInt32?, holes: [Int] = [], lastSlot: UInt32 = 0

        mutating func add(_ o: Object, _ i: Int, _ b: Box, to slot: UInt32) {
            members.insert(o.id)
            parts.append(SIMD4(UInt32(i), 0, UInt32(o.boolean.rawValue), slot))
            if o.boolean == .positive {
                box = union(box, b)
                material = material ?? UInt32(i)
            } else if o.boolean == .negative && !o.transferMaterial {
                holes.append(i)
            }
        }
    }
    func addItems() {
        let solids = scene.objects.filter(startsSolid).map { g in
            var s = Solid()
            collect(g.id, 0, &s)
            return s
        }
        let used = solids.reduce(into: Set<UUID>()) { $0.formUnion($1.members) }
        let groups = solids.filter { $0.material != nil }
        for g in groups { for hole in g.holes { obj[hole * Self.objectRows + 8].w = bits(g.material!) } }

        var entries: [SIMD4<UInt32>] = [], space: [Box] = []
        for (i, id) in ids.enumerated() where !used.contains(id) {
            if let b = boxes[i] {
                entries.append(SIMD4(UInt32(i), 0, look(i), 0))
                space.append(b)
            } else {
                planes.append(UInt32(i))
            }
        }
        itemCount = entries.count + groups.count
        var start = UInt32(itemCount)
        for g in groups {
            entries.append(SIMD4(start, UInt32(g.parts.count), shadow(g), 0))
            space.append(g.box)
            start += UInt32(g.parts.count)
        }
        let tree = BVH(lo: space.map(\.lo), hi: space.map(\.hi), leaf: 2, deepest: 20)
        items = tree.order.map { entries[Int($0)] } + groups.flatMap(\.parts)
        top = tree.nodes.flatMap { [F4($0.lo, bits($0.left)), F4($0.hi, bits($0.count))] }
    }
    private func look(_ i: Int) -> UInt32 { obj[i * Self.objectRows + 6].w.bitPattern }
    /// A group stops light when all its parts do. It casts no shadow when none does.
    private func shadow(_ g: Solid) -> UInt32 {
        let parts = g.parts.filter { $0.x != .max }.map { look(Int($0.x)) & (Self.blocks | Self.clear) }
        if parts.allSatisfy({ $0 == Self.blocks }) { return Self.blocks }
        return parts.contains { $0 != 0 } ? Self.clear : 0
    }
    private func hasSolids(_ group: UUID) -> Bool {
        scene.children(group).contains { $0.boolean != .neutral && !$0.hidden }
    }
    /// A group with solids that is not itself part of a larger one.
    private func startsSolid(_ g: Object) -> Bool {
        guard g.kind == .group, !g.hidden, hasSolids(g.id) else { return false }
        let inside = g.parent.map { scene[$0]?.kind == .group && hasSolids($0) } ?? false
        return g.boolean == .neutral || !inside
    }
    /// Lists the parts of a group. Groups inside it get a slot of their own, up to the 32 that the shader has.
    private func collect(_ group: UUID, _ slot: UInt32, _ s: inout Solid) {
        for o in scene.children(group) where o.boolean != .neutral && !o.hidden {
            if o.kind == .group {
                s.lastSlot += 1
                let own = min(s.lastSlot, 31)
                collect(o.id, own, &s)
                s.parts.append(SIMD4(.max, own, UInt32(o.boolean.rawValue), slot))
            } else if let i = index[o.id], let b = boxes[i] {
                s.add(o, i, b, to: slot)
            }
        }
    }
}
