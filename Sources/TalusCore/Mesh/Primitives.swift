import Foundation
import simd

extension Mesh {
    public static func icosphere(_ sub: Int) -> Mesh {
        let t: Float = (1 + sqrt(5)) / 2
        var m = Mesh()
        m.positions = [
            V3(-1, t, 0), V3(1, t, 0), V3(-1, -t, 0), V3(1, -t, 0), V3(0, -1, t), V3(0, 1, t), V3(0, -1, -t),
            V3(0, 1, -t), V3(t, 0, -1), V3(t, 0, 1), V3(-t, 0, -1), V3(-t, 0, 1),
        ].map { normalize($0) }
        m.triangles = [
            0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8, 3, 9, 4,
            3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
        ]
        for _ in 0..<sub {
            m.subdivide()
            m.positions = m.positions.map { normalize($0) }
        }
        return m
    }
    /// A boulder: sphere cut by random planes and roughened with noise.
    public static func stone(seed: Int) -> Mesh {
        var m = icosphere(4), r = SplitMix(UInt64(seed))
        func any() -> Float { .random(in: -1...1, using: &r) }
        let cuts = (0..<14).map { _ -> (side: V3, distance: Float) in
            let side = V3(any(), any(), any())
            return (normalize(side + 1e-4), .random(in: 0.55...0.95, using: &r))
        }
        for i in m.positions.indices {
            var p = m.positions[i]
            for c in cuts {
                let k = dot(p, c.side)
                if k > c.distance { p -= c.side * (k - c.distance) * 0.92 }
            }
            let q = p * 2.2 + Float(seed % 97)
            p *= 1 + 0.16 * (fbm(q.x + q.z * 0.7, q.y - q.z * 0.6, seed, 5) - 0.5)
            m.positions[i] = p
        }
        _ = m.normalizeToUnitBox()
        return m
    }
    /// Mesh stand-in for a primitive, for export and wireframes.
    public static func primitive(_ o: Object, detail n: Int = 32) -> Mesh? {
        var m = Mesh()
        switch o.kind {
        case .sphere:
            m.addGrid(n, n / 2) { u, v in
                V3(cos(u * turn) * sin(v * .pi), -cos(v * .pi), sin(u * turn) * sin(v * .pi)) / 2
            }
        case .torus: m.addTorus(o.torusRadius / 2, n)
        case .cylinder:
            m.addWall(n) { _ in 1 }
            m.addDisc(n, y: 0.5)
            m.addDisc(n, y: -0.5, down: true)
        case .cone:
            m.addWall(n) { 1 - $0 }
            m.addDisc(n, y: -0.5, down: true)
        case .disc: m.addDisc(n, y: 0)
        case .square: m.addGrid(1, 1) { u, v in V3(u - 0.5, 0, v - 0.5) }
        case .cube: m.addCube()
        case .pyramid: m.addPyramid()
        case .terrain: return o.terrain.map { $0.mesh(grid: min($0.n, 257)) }
        default: return nil
        }
        m.computeNormals()
        return m
    }

    // MARK: parts
    /// A sheet of w × h cells bent into shape: `place` gets u and v from 0 to 1.
    private mutating func addGrid(_ w: Int, _ h: Int, _ place: (Float, Float) -> V3) {
        let first = UInt32(positions.count), row = UInt32(w + 1)
        for j in 0...h {
            for i in 0...w {
                let u = Float(i) / Float(w), v = Float(j) / Float(h)
                positions.append(place(u, v))
                uvs.append(SIMD2(u, v))
            }
        }
        for j in 0..<UInt32(h) {
            for i in 0..<UInt32(w) {
                let a = first + j * row + i
                triangles += [a, a + row, a + 1, a + 1, a + row, a + row + 1]
            }
        }
    }
    /// The side of a cylinder or cone; `width` gives its width at each height.
    private mutating func addWall(_ n: Int, _ width: (Float) -> Float) {
        addGrid(n, 1) { u, v in V3(cos(u * turn) * width(v) / 2, v - 0.5, sin(u * turn) * width(v) / 2) }
    }
    private mutating func addDisc(_ n: Int, y: Float, down: Bool = false) {
        addGrid(n, 1) { u, v in
            let r = down ? v : 1 - v
            return V3(cos(u * turn) * r / 2, y, sin(u * turn) * r / 2)
        }
    }
    private mutating func addTorus(_ thickness: Float, _ n: Int) {
        let r = thickness, middle = 0.5 - r
        addGrid(n, n / 2) { u, v in
            let out = middle + r * cos(v * turn)
            return V3(out * cos(u * turn), r * sin(v * turn), out * sin(u * turn))
        }
    }
    private mutating func addCube() {
        for s: Float in [-0.5, 0.5] {
            for axis in 0..<3 {
                addGrid(1, 1) { u, v in
                    var p = V3()
                    p[axis] = s
                    p[(axis + 1) % 3] = (s > 0 ? v : u) - 0.5
                    p[(axis + 2) % 3] = (s > 0 ? u : v) - 0.5
                    return p
                }
            }
        }
    }
    private mutating func addPyramid() {
        let c = [V3(-0.5, -0.5, -0.5), V3(0.5, -0.5, -0.5), V3(0.5, -0.5, 0.5), V3(-0.5, -0.5, 0.5)]
        for i in 0..<4 {
            triangles += [0, 2, 1].map { UInt32(positions.count) + $0 }
            positions += [c[i], c[(i + 1) % 4], V3(0, 0.5, 0)]
            uvs += [SIMD2(0, 0), SIMD2(1, 0), SIMD2(0.5, 1)]
        }
        let b = UInt32(positions.count)
        positions += c
        uvs += [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)]
        triangles += [b, b + 1, b + 2, b, b + 2, b + 3]
    }
}
private let turn = 2 * Float.pi
