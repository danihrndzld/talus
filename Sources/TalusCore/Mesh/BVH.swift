import simd

/// Binned bounding volume hierarchy. Leaves index into `order`.
struct BVH {
    typealias Node = (lo: V3, hi: V3, left: UInt32, count: UInt32)
    var nodes: [Node] = [], order: [Int32]

    /// A tree over the triangles of a mesh.
    init(_ m: Mesh) {
        let boxes = stride(from: 0, to: m.triangles.count, by: 3).map { t -> Box in
            let a = m.positions[Int(m.triangles[t])], b = m.positions[Int(m.triangles[t + 1])]
            let c = m.positions[Int(m.triangles[t + 2])]
            return (simd_min(a, simd_min(b, c)), simd_max(a, simd_max(b, c)))
        }
        self.init(lo: boxes.map(\.lo), hi: boxes.map(\.hi))
    }
    init(lo: [V3], hi: [V3], leaf: Int = 4, deepest: Int = 40) {
        order = (0..<Int32(lo.count)).map { $0 }
        guard !lo.isEmpty else { return }
        let empty: Node = (.zero, .zero, 0, 0)
        nodes.reserveCapacity(lo.count)
        nodes.append(empty)
        var todo = [(node: 0, range: 0..<lo.count, depth: 0)]
        while let (node, range, depth) = todo.popLast() {
            let (box, middles) = measure(range, lo, hi), size = middles.hi - middles.lo
            let axis = Self.longest(size)
            // the depth cap keeps the lists of nodes still to visit in Talus.metal (`st`) from overflowing
            if range.count <= leaf || (size[axis] <= 0 && range.count <= 32) || depth > deepest {
                nodes[node] = (box.lo, box.hi, UInt32(range.lowerBound), UInt32(range.count))
                continue
            }
            var middle = (range.lowerBound + range.upperBound) / 2
            if size[axis] > 0 {
                let bins = Bins(axis: axis, from: middles.lo[axis], size: size[axis])
                middle = split(range, bins, lo, hi) ?? middle
            }
            let left = nodes.count
            nodes += [empty, empty]
            nodes[node] = (box.lo, box.hi, UInt32(left), 0)
            todo.append((left, range.lowerBound..<middle, depth + 1))
            todo.append((left + 1, middle..<range.upperBound, depth + 1))
        }
    }
    private static func longest(_ size: V3) -> Int {
        size.x > size.y ? (size.x > size.z ? 0 : 2) : (size.y > size.z ? 1 : 2)
    }
    /// The space that these boxes fill, and the space that their middles (times two) fill.
    private func measure(_ range: Range<Int>, _ lo: [V3], _ hi: [V3]) -> (Box, Box) {
        var box = emptyBox, middles = emptyBox
        for k in range {
            let i = Int(order[k]), c = lo[i] + hi[i]
            box = union(box, (lo[i], hi[i]))
            middles = union(middles, (c, c))
        }
        return (box, middles)
    }
    /// Puts the boxes of the cheaper left side first and returns where the right side starts.
    private mutating func split(_ range: Range<Int>, _ bins: Bins, _ lo: [V3], _ hi: [V3]) -> Int? {
        func bin(_ k: Int) -> Int {
            let i = Int(order[k])
            return bins.number(lo[i][bins.axis] + hi[i][bins.axis])
        }
        var count = [Int](repeating: 0, count: Bins.count), box = [Box](repeating: emptyBox, count: Bins.count)
        for k in range {
            let q = bin(k), i = Int(order[k])
            count[q] += 1
            box[q] = union(box[q], (lo[i], hi[i]))
        }
        let cut = Bins.bestCut(count, box, of: range.count)
        var p = range.lowerBound
        for k in range where bin(k) <= cut {
            order.swapAt(p, k)
            p += 1
        }
        return p > range.lowerBound && p < range.upperBound ? p : nil
    }
}
/// Equal slices of a range along one axis.
private struct Bins {
    static let count = 12
    let axis: Int, from: Float, size: Float
    func number(_ middle: Float) -> Int { min(Self.count - 1, Int((middle - from) / size * Float(Self.count))) }

    /// The slice after which to cut, so that rays test as little surface as possible.
    static func bestCut(_ count: [Int], _ box: [Box], of total: Int) -> Int {
        let right = costs(count.reversed(), box.reversed()), left = costs(count, box)
        var best = Float.infinity, cut = 0, n = 0
        for q in 0..<Self.count - 1 {
            n += count[q]
            guard n > 0 && n < total else { continue }
            let cost = left[q] + right[Self.count - 2 - q]
            if cost < best { (best, cut) = (cost, q) }
        }
        return cut
    }
    /// Surface times boxes, for the first slice, the first two, the first three…
    private static func costs(_ count: [Int], _ box: [Box]) -> [Float] {
        var all = emptyBox, n = 0
        return zip(count, box).map { c, b in
            all = union(all, b)
            n += c
            return n > 0 ? area(all) * Float(n) : 0
        }
    }
    private static func area(_ b: Box) -> Float {
        let d = simd_max(b.hi - b.lo, .zero)
        return d.x * d.y + d.y * d.z + d.z * d.x
    }
}
