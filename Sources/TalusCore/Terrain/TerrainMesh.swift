import Foundation

public extension Terrain {
    /// Triangle mesh in the unit box. `error` > 0 merges flat areas (adaptive tessellation).
    func mesh(grid: Int, error: Float = 0) -> Mesh {
        var b = TerrainMesher(land: self, grid: max(2, min(grid, n)), error: error)
        let step = error > 0 ? 16 : 1
        for j in stride(from: 0, to: b.grid - 1, by: step) {
            for i in stride(from: 0, to: b.grid - 1, by: step) { b.quad(i, j, step) }
        }
        b.mesh.computeNormals()
        return b.mesh
    }
}
private struct TerrainMesher {
    let land: Terrain, grid: Int, error: Float
    var mesh = Mesh(), known: [Int: UInt32] = [:]

    init(land: Terrain, grid: Int, error: Float) {
        self.land = land
        self.grid = grid
        self.error = error
    }
    func height(_ i: Int, _ j: Int) -> Float { land.sample(Float(i) / Float(grid - 1), Float(j) / Float(grid - 1)) }
    func clipped(_ i: Int, _ j: Int) -> Bool {
        let y = height(i, j)
        return y < land.clipLow || y > land.clipHigh
    }
    mutating func vertex(_ i: Int, _ j: Int) -> UInt32 {
        let k = j * grid + i
        if let v = known[k] { return v }
        let u = Float(i) / Float(grid - 1), w = Float(j) / Float(grid - 1), v = UInt32(mesh.positions.count)
        mesh.positions.append(V3(u - 0.5, land.sample(u, w) - 0.5, w - 0.5))
        mesh.uvs.append(SIMD2(u, w))
        known[k] = v
        return v
    }
    /// Covers one square of `size` cells, in four parts when a flat one would be too far from the land.
    mutating func quad(_ i: Int, _ j: Int, _ size: Int) {
        let a = min(i + size, grid - 1), b = min(j + size, grid - 1)
        guard a > i, b > j else { return }
        if size > 1 && distance(i, j, a, b) > error {
            let k = size / 2
            for (x, y) in [(i, j), (i + k, j), (i, j + k), (i + k, j + k)] { quad(x, y, k) }
            return
        }
        if clipped(i, j) && clipped(a, b) { return }
        if size == 1 || error == 0 {
            let near = [vertex(i, j), vertex(i, b), vertex(a, j)]
            mesh.triangles += near + [near[2], near[1], vertex(a, b)]
        } else {
            fan(i, j, a, b)
        }
    }
    /// The farthest that the land is from a flat patch between the four corners.
    private func distance(_ i: Int, _ j: Int, _ a: Int, _ b: Int) -> Float {
        let c = [height(i, j), height(a, j), height(i, b), height(a, b)]
        var worst: Float = 0
        for y in j...b {
            for x in i...a {
                let u = Float(x - i) / Float(a - i), w = Float(y - j) / Float(b - j)
                let near = c[0] * (1 - u) + c[1] * u, far = c[2] * (1 - u) + c[3] * u
                worst = max(worst, abs(near * (1 - w) + far * w - height(x, y)))
            }
        }
        return worst
    }
    /// Triangles from the middle to every border vertex, so neighbours of another size share them all (no cracks).
    private mutating func fan(_ i: Int, _ j: Int, _ a: Int, _ b: Int) {
        let middle = vertex((i + a) / 2, (j + b) / 2)
        var ring: [UInt32] = []
        for y in j..<b { ring.append(vertex(i, y)) }
        for x in i..<a { ring.append(vertex(x, b)) }
        for y in stride(from: b, to: j, by: -1) { ring.append(vertex(a, y)) }
        for x in stride(from: a, to: i, by: -1) { ring.append(vertex(x, j)) }
        for q in ring.indices { mesh.triangles += [middle, ring[q], ring[(q + 1) % ring.count]] }
    }
}
