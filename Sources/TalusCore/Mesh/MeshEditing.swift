import Foundation
import simd

extension Mesh {
    public mutating func computeNormals() {
        var sum = [V3](repeating: .zero, count: positions.count)
        for t in stride(from: 0, to: triangles.count, by: 3) {
            let a = Int(triangles[t]), b = Int(triangles[t + 1]), c = Int(triangles[t + 2])
            let side = cross(positions[b] - positions[a], positions[c] - positions[a])
            for i in [a, b, c] { sum[i] += side }
        }
        normals = sum.map { length($0) > 1e-20 ? normalize($0) : V3(0, 1, 0) }
    }
    /// Centre the mesh in the unit box; returns the transform that restores its original place and size.
    public mutating func normalizeToUnitBox() -> Xform {
        guard let first = positions.first else { return Xform() }
        let lo = positions.reduce(first, simd_min), hi = positions.reduce(first, simd_max)
        let middle = (lo + hi) / 2, size = simd_max(hi - lo, V3(repeating: 1e-5))
        for i in positions.indices { positions[i] = (positions[i] - middle) / size }
        computeNormals()
        return Xform(pos: middle, scale: size)
    }
    public mutating func add(_ o: Mesh, _ m: float4x4 = matrix_identity_float4x4) {
        let first = UInt32(positions.count)
        positions += o.positions.map(m.point)
        uvs += o.uvs.count == o.positions.count ? o.uvs : [SIMD2<Float>](repeating: .zero, count: o.positions.count)
        triangles += o.triangles.map { $0 + first }
    }
    /// Merge vertices that share a cell of side `eps`.
    public mutating func weld(_ eps: Float = 1e-4) {
        var known: [SIMD3<Int32>: UInt32] = [:], kept: [Int] = []
        let new = positions.enumerated().map { i, p -> UInt32 in
            let cell = SIMD3<Int32>(Int32(p.x / eps), Int32(p.y / eps), Int32(p.z / eps))
            if let k = known[cell] { return k }
            kept.append(i)
            known[cell] = UInt32(kept.count - 1)
            return UInt32(kept.count - 1)
        }
        uvs = uvs.count == positions.count ? kept.map { uvs[$0] } : []
        positions = kept.map { positions[$0] }
        triangles = triangles.map { new[Int($0)] }
        computeNormals()
    }
    /// Move every vertex towards the middle of its neighbours: the mesh editor's smoothing control.
    public mutating func relax(_ k: Float = 0.5) {
        var sum = [V3](repeating: .zero, count: positions.count), n = [Float](repeating: 0, count: positions.count)
        for t in stride(from: 0, to: triangles.count, by: 3) {
            for e in 0..<3 {
                let a = Int(triangles[t + e]), b = Int(triangles[t + (e + 1) % 3])
                sum[a] += positions[b]
                sum[b] += positions[a]
                n[a] += 1
                n[b] += 1
            }
        }
        for i in positions.indices where n[i] > 0 { positions[i] += (sum[i] / n[i] - positions[i]) * k }
        computeNormals()
    }
    /// Split each triangle in four.
    public mutating func subdivide() {
        var known: [UInt64: UInt32] = [:], out: [UInt32] = []
        let hasUV = uvs.count == positions.count
        func middle(_ a: UInt32, _ b: UInt32) -> UInt32 {
            let edge = UInt64(min(a, b)) << 32 | UInt64(max(a, b))
            if let m = known[edge] { return m }
            let m = UInt32(positions.count)
            positions.append((positions[Int(a)] + positions[Int(b)]) / 2)
            if hasUV { uvs.append((uvs[Int(a)] + uvs[Int(b)]) / 2) }
            known[edge] = m
            return m
        }
        for t in stride(from: 0, to: triangles.count, by: 3) {
            let a = triangles[t], b = triangles[t + 1], c = triangles[t + 2]
            let d = middle(a, b), e = middle(b, c), f = middle(c, a)
            out += [a, d, f, d, b, e, f, e, c, d, e, f]
        }
        triangles = out
        computeNormals()
    }
}
