import Foundation
import simd

/// What a dragged thing can touch: the ground, land, water, flat tops and the sides of straight cubes. It is read once, when the drag starts.
// shortcut: spheres, stones and meshes hold nothing, trace a ray to them if people miss it
public struct Surroundings {
    /// The box of what moves.
    public let box: (lo: V3, hi: V3)?
    private struct Land { let name: String, terrain: Terrain, world: float4x4, local: float4x4 }
    private struct Block { let id: String, name: String, lo: V3, hi: V3, sides: Bool }
    private struct Level { let id: String, name: String, y: Float }
    private var lands: [Land] = [], blocks: [Block] = [], levels: [Level] = [], ground: Float = 0
    /// What it rested on at the start, and whether it was above the ground.
    private var resting: String?, above = false
    static let floor = "floor"

    public init(_ s: Scene, moving: Set<UUID>) {
        let worlds = s.worlds(), mine = moving.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) }
        let solid = s.objects.filter { !s.hides($0) && $0.kind.isSolid }
        let parts = solid.filter { mine.contains($0.id) }.map { s.bounds($0, worlds) }
        box = parts.isEmpty ? nil : parts.reduce(emptyBox, union)
        // land overlaps other land on purpose
        let isLand = solid.contains { mine.contains($0.id) && $0.kind == .terrain }
        for o in solid where !mine.contains(o.id) && o.boolean != .negative {
            let m = worlds[o.id]!, b = s.bounds(o, worlds), id = o.id.uuidString
            guard Self.straight(m, 1) == 1 else { continue }
            switch o.kind {
            case .terrain:
                if let t = o.terrain, !isLand {
                    lands.append(Land(name: o.name, terrain: t, world: m, local: m.inverse))
                }
            case .cube:
                let sides = Self.straight(m, 0) != nil && Self.straight(m, 2) != nil
                blocks.append(Block(id: id, name: o.name, lo: b.0, hi: b.1, sides: sides))
            case .cylinder, .disc, .square:
                blocks.append(Block(id: id, name: o.name, lo: b.0, hi: b.1, sides: false))
            default: break
            }
        }
        for o in s.objects where o.kind == .plane && !s.hides(o) && !mine.contains(o.id) {
            let m = worlds[o.id]!
            if Self.straight(m, 1) == 1 { levels.append(Level(id: o.id.uuidString, name: o.name, y: m[3].y)) }
        }
        if let low = levels.indices.min(by: { levels[$0].y < levels[$1].y }) { ground = levels.remove(at: low).y }
        let start = contacts(1, moved: .zero)
        resting = start.first { abs($0.at) <= Magnet.touching }?.id
        above = start.contains { $0.stops && $0.at <= Magnet.touching }
    }
    /// The axis of the world that an axis of an object follows, if it follows one.
    private static func straight(_ m: float4x4, _ axis: Int) -> Int? {
        let d = abs(normalize(V3(m[axis].x, m[axis].y, m[axis].z)))
        return (0..<3).first { d[$0] > 0.99999 }
    }

    /// The places that it meets along an axis (0 to 2), measured from where it started. `moved` is where the drag has taken it on the other two.
    public func contacts(_ axis: Int, moved: V3) -> [Magnet.Contact] {
        guard let (lo, hi) = box else { return [] }
        var out: [Magnet.Contact] = []
        if axis == 1 {
            out = [Magnet.Contact(Self.floor, max(ground, land(moved)?.y ?? ground) - lo.y, stops: true)]
            out += levels.map { Magnet.Contact($0.id, $0.y - lo.y) }
        }
        for b in blocks where faces(b, axis, lo + moved, hi + moved) {
            if axis == 1 || b.sides { out.append(Magnet.Contact(b.id, b.hi[axis] - lo[axis])) }
            if b.sides { out.append(Magnet.Contact(b.id + "+", b.lo[axis] - hi[axis])) }
        }
        return out
    }
    /// Whether a block lies ahead or behind on an axis, and not just beside it.
    private func faces(_ b: Block, _ axis: Int, _ lo: V3, _ hi: V3) -> Bool {
        (0..<3).allSatisfy { $0 == axis || min(hi[$0], b.hi[$0]) - max(lo[$0], b.lo[$0]) > 1e-3 }
    }
    /// The highest land under the middle of what moves.
    private func land(_ moved: V3) -> (y: Float, name: String)? {
        guard let (lo, hi) = box else { return nil }
        let p = (lo + hi) / 2 + moved
        return lands.compactMap { l in
            let q = l.local.point(V3(p.x, 0, p.z))
            guard let h = l.terrain.surface(q.x + 0.5, q.z + 0.5) else { return nil }
            return (l.world.point(V3(q.x, h, q.z)).y, l.name)
        }.max { $0.y < $1.y }
    }
    /// What to say while a contact holds.
    public func words(_ id: String, moved: V3) -> String {
        if id == Self.floor { return land(moved).flatMap { $0.y >= ground ? "On \($0.name)" : nil } ?? "On the ground" }
        let name = blocks.first { id.hasPrefix($0.id) }?.name ?? levels.first { $0.id == id }?.name
        return "Touching \(name ?? "")"
    }
    /// What carries it while it slides over the land: the place where it rested, or a hill in its way. Nothing when it only keeps its height.
    func support(moved: V3) -> Magnet.Contact? {
        let now = contacts(1, moved: moved), rest = now.first { $0.id == resting }
        return now.first { $0.stops && above && $0.at > 0 } ?? rest
    }
}
extension Kind {
    /// Whether it has a body that can rest on something.
    fileprivate var isSolid: Bool { ![.group, .plane, .slab, .light, .path].contains(self) }
}
extension Terrain {
    /// The height that a render shows at a place, in the unit box of the object, or nothing in a hole.
    fileprivate func surface(_ u: Float, _ v: Float) -> Float? {
        guard n > 1, (0...1).contains(u), (0...1).contains(v) else { return nil }
        let x = u * Float(n - 1), y = v * Float(n - 1), i = min(n - 2, Int(x)), j = min(n - 2, Int(y))
        let a = x - Float(i), b = y - Float(j), right = at(i + 1, j), back = at(i, j + 1)
        // two triangles for each cell, like the renderer
        let near = at(i, j), far = at(i + 1, j + 1)
        let h =
            a + b <= 1
            ? near + a * (right - near) + b * (back - near)
            : far + (1 - a) * (back - far) + (1 - b) * (right - far)
        guard h >= clipLow, h <= clipHigh else { return nil }
        return lattice ? h / 2 : h - 0.5
    }
}
