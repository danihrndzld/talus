import Compression
import Foundation
import simd

/// How many bytes one file may still decompress to, shared by all its meshes and terrains.
final class Budget { static let key = CodingUserInfoKey(rawValue: "budget")!; var left = 1 << 30 }
/// Decompresses data from a file, and stops as soon as it grows past `limit` bytes or uses up the budget of the file.
func inflate(_ d: Data, limit: Int = .max, _ budget: Budget?) throws -> Data {
    guard !d.isEmpty else { return d }; let limit = min(limit, budget?.left ?? Budget().left)
    var at = d.startIndex, out = Data();
    let f = try InputFilter<Data>(.decompress, using: .lzfse) { n in
        let e = min(at + n, d.endIndex); defer { at = e }; return at < e ? d[at..<e] : nil
    }
    while let part = try f.readData(ofLength: 1 << 16), !part.isEmpty {
        out.append(part); if out.count > limit { throw CocoaError(.fileReadTooLarge) }
    }
    budget?.left -= out.count; return out
}

public struct Mesh: Codable, Equatable {
    public var positions: [V3] = [], normals: [V3] = [], uvs: [SIMD2<Float>] = [], triangles: [UInt32] = [],
        smooth = true
    public init() {}
    enum CodingKeys: CodingKey { case p, n, u, t, smooth }
    static func pack(_ f: [Float]) -> Data {
        let d = f.withUnsafeBytes { Data($0) }; return (try? (d as NSData).compressed(using: .lzfse) as Data) ?? d
    }
    static func unpack(_ d: Data, _ b: Budget?) throws -> [Float] {
        let r = try inflate(d, b);
        return r.withUnsafeBytes { b in
            (0..<b.count / 4).map { b.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
        }
    }
    public init(from d: Decoder) throws {
        let b = d.userInfo[Budget.key] as? Budget, c = try d.container(keyedBy: CodingKeys.self),
            p = try Self.unpack(c.decode(Data.self, forKey: .p), b),
            n = try Self.unpack(c.decode(Data.self, forKey: .n), b),
            u = try Self.unpack(c.decode(Data.self, forKey: .u), b)
        positions = stride(from: 0, to: p.count - p.count % 3, by: 3).map { V3(p[$0], p[$0 + 1], p[$0 + 2]) };
        normals = stride(from: 0, to: n.count - n.count % 3, by: 3).map { V3(n[$0], n[$0 + 1], n[$0 + 2]) };
        uvs = stride(from: 0, to: u.count - u.count % 2, by: 2).map { SIMD2(u[$0], u[$0 + 1]) }
        triangles = try Self.unpack(c.decode(Data.self, forKey: .t), b).map(\.bitPattern);
        smooth = try c.decode(Bool.self, forKey: .smooth)
        guard positions.allSatisfy({ length($0).isFinite }), triangles.count % 3 == 0,
            triangles.allSatisfy({ Int($0) < positions.count })
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .t, in: c, debugDescription: "Mesh has missing or invalid vertices")
        }
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self);
        try c.encode(Self.pack(positions.flatMap { [$0.x, $0.y, $0.z] }), forKey: .p);
        try c.encode(Self.pack(normals.flatMap { [$0.x, $0.y, $0.z] }), forKey: .n);
        try c.encode(Self.pack(uvs.flatMap { [$0.x, $0.y] }), forKey: .u);
        try c.encode(Self.pack(triangles.map { Float(bitPattern: $0) }), forKey: .t);
        try c.encode(smooth, forKey: .smooth)
    }
    public mutating func computeNormals() {
        var n = [V3](repeating: .zero, count: positions.count)
        for t in stride(from: 0, to: triangles.count, by: 3) {
            let a = Int(triangles[t]), b = Int(triangles[t + 1]), c = Int(triangles[t + 2]),
                f = cross(positions[b] - positions[a], positions[c] - positions[a])
            ; n[a] += f; n[b] += f; n[c] += f
        }
        normals = n.map { length($0) > 1e-20 ? normalize($0) : V3(0, 1, 0) }
    }
    /// Centre the mesh in the unit box; returns the transform that restores its original place and size.
    public mutating func normalizeToUnitBox() -> Xform {
        guard let f = positions.first else { return Xform() };
        let lo = positions.reduce(f, simd_min), hi = positions.reduce(f, simd_max), c = (lo + hi) / 2,
            s = simd_max(hi - lo, V3(repeating: 1e-5))
        ; for i in positions.indices { positions[i] = (positions[i] - c) / s }; computeNormals();
        return Xform(pos: c, scale: s)
    }
    public mutating func add(_ o: Mesh, _ m: float4x4 = matrix_identity_float4x4) {
        let b = UInt32(positions.count); positions += o.positions.map(m.point);
        uvs += o.uvs.count == o.positions.count ? o.uvs : [SIMD2<Float>](repeating: .zero, count: o.positions.count);
        triangles += o.triangles.map { $0 + b }
    }
    /// Merge equal vertices, then relax them: the mesh editor's smoothing control.
    public mutating func weld(_ eps: Float = 1e-4) {
        var map: [SIMD3<Int32>: UInt32] = [:], np: [V3] = [], nu: [SIMD2<Float>] = [], idx = [UInt32]();
        for (i, p) in positions.enumerated() {
            let k = SIMD3<Int32>(Int32(p.x / eps), Int32(p.y / eps), Int32(p.z / eps));
            if let e = map[k] {
                idx.append(e)
            } else {
                map[k] = UInt32(np.count); idx.append(UInt32(np.count)); np.append(p);
                if i < uvs.count { nu.append(uvs[i]) }
            }
        }; positions = np; uvs = nu.count == np.count ? nu : []; triangles = triangles.map { idx[Int($0)] };
        computeNormals()
    }
    public mutating func relax(_ k: Float = 0.5) {
        var s = [V3](repeating: .zero, count: positions.count), c = [Float](repeating: 0, count: positions.count);
        for t in stride(from: 0, to: triangles.count, by: 3) {
            for e in 0..<3 {
                let a = Int(triangles[t + e]), b = Int(triangles[t + (e + 1) % 3]); s[a] += positions[b];
                s[b] += positions[a]; c[a] += 1; c[b] += 1
            }
        }; for i in positions.indices where c[i] > 0 { positions[i] += (s[i] / c[i] - positions[i]) * k };
        computeNormals()
    }
    /// Split each triangle in four.
    public mutating func subdivide() {
        var mid: [UInt64: UInt32] = [:], out: [UInt32] = []; let hasUV = uvs.count == positions.count
        func m(_ a: UInt32, _ b: UInt32) -> UInt32 {
            let k = UInt64(min(a, b)) << 32 | UInt64(max(a, b)); if let e = mid[k] { return e };
            positions.append((positions[Int(a)] + positions[Int(b)]) / 2);
            if hasUV { uvs.append((uvs[Int(a)] + uvs[Int(b)]) / 2) }; mid[k] = UInt32(positions.count - 1);
            return mid[k]!
        }
        for t in stride(from: 0, to: triangles.count, by: 3) {
            let a = triangles[t], b = triangles[t + 1], c = triangles[t + 2], d = m(a, b), e = m(b, c), f = m(c, a);
            out += [a, d, f, d, b, e, f, e, c, d, e, f]
        }; triangles = out; computeNormals()
    }

    public static func icosphere(_ sub: Int) -> Mesh {
        let t: Float = (1 + sqrt(5)) / 2; var m = Mesh();
        m.positions = [
            V3(-1, t, 0), V3(1, t, 0), V3(-1, -t, 0), V3(1, -t, 0), V3(0, -1, t), V3(0, 1, t), V3(0, -1, -t),
            V3(0, 1, -t), V3(t, 0, -1), V3(t, 0, 1), V3(-t, 0, -1), V3(-t, 0, 1),
        ].map { normalize($0) }
        m.triangles = [
            0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8, 3, 9, 4,
            3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1,
        ]
        for _ in 0..<sub { m.subdivide(); m.positions = m.positions.map { normalize($0) } }; return m
    }
    /// A boulder: sphere cut by random planes and roughened with noise.
    public static func stone(seed: Int) -> Mesh {
        var m = icosphere(4), r = SplitMix(UInt64(seed));
        let cuts = (0..<14).map { _ in
            (
                normalize(
                    V3(.random(in: -1...1, using: &r), .random(in: -1...1, using: &r), .random(in: -1...1, using: &r))
                        + 1e-4), Float.random(in: 0.55...0.95, using: &r)
            )
        }
        for i in m.positions.indices {
            var p = m.positions[i]; for (n, d) in cuts { let k = dot(p, n); if k > d { p -= n * (k - d) * 0.92 } };
            let q = p * 2.2 + Float(seed % 97); p *= 1 + 0.16 * (fbm(q.x + q.z * 0.7, q.y - q.z * 0.6, seed, 5) - 0.5);
            m.positions[i] = p
        }
        _ = m.normalizeToUnitBox(); return m
    }
    /// Mesh stand-in for a primitive, for export and wireframes.
    public static func primitive(_ o: Object, detail n: Int = 32) -> Mesh? {
        var m = Mesh();
        func grid(_ w: Int, _ h: Int, _ f: (Float, Float) -> V3) {
            let b = UInt32(m.positions.count);
            for j in 0...h {
                for i in 0...w {
                    let u = Float(i) / Float(w), v = Float(j) / Float(h); m.positions.append(f(u, v));
                    m.uvs.append(SIMD2(u, v))
                }
            }; let W = UInt32(w + 1);
            for j in 0..<UInt32(h) {
                for i in 0..<UInt32(w) {
                    let a = b + j * W + i; m.triangles += [a, a + W, a + 1, a + 1, a + W, a + W + 1]
                }
            }
        }
        let T = 2 * Float.pi
        switch o.kind {
        case .sphere:
            grid(n, n / 2) { u, v in V3(cos(u * T) * sin(v * .pi), -cos(v * .pi), sin(u * T) * sin(v * .pi)) / 2 }
        case .torus:
            let r = o.torusRadius / 2, R = 0.5 - r;
            grid(n, n / 2) { u, v in
                V3((R + r * cos(v * T)) * cos(u * T), r * sin(v * T), (R + r * cos(v * T)) * sin(u * T))
            }
        case .cylinder:
            grid(n, 1) { u, v in V3(cos(u * T) / 2, v - 0.5, sin(u * T) / 2) };
            grid(n, 1) { u, v in V3(cos(u * T) * (1 - v) / 2, 0.5, sin(u * T) * (1 - v) / 2) };
            grid(n, 1) { u, v in V3(cos(u * T) * v / 2, -0.5, sin(u * T) * v / 2) }
        case .cone:
            grid(n, 1) { u, v in V3(cos(u * T) * (1 - v) / 2, v - 0.5, sin(u * T) * (1 - v) / 2) };
            grid(n, 1) { u, v in V3(cos(u * T) * v / 2, -0.5, sin(u * T) * v / 2) }
        case .disc: grid(n, 1) { u, v in V3(cos(u * T) * (1 - v) / 2, 0, sin(u * T) * (1 - v) / 2) }
        case .square: grid(1, 1) { u, v in V3(u - 0.5, 0, v - 0.5) }
        case .cube:
            for s in [Float(-0.5), 0.5] {
                for a in 0..<3 {
                    grid(1, 1) { u, v in
                        var p = V3(); p[a] = s; p[(a + 1) % 3] = (s > 0 ? v : u) - 0.5;
                        p[(a + 2) % 3] = (s > 0 ? u : v) - 0.5; return p
                    }
                }
            }
        case .pyramid:
            let c = [V3(-0.5, -0.5, -0.5), V3(0.5, -0.5, -0.5), V3(0.5, -0.5, 0.5), V3(-0.5, -0.5, 0.5)];
            for i in 0..<4 {
                m.triangles += [0, 2, 1].map { UInt32(m.positions.count) + $0 };
                m.positions += [c[i], c[(i + 1) % 4], V3(0, 0.5, 0)];
                m.uvs += [SIMD2(0, 0), SIMD2(1, 0), SIMD2(0.5, 1)]
            }; let b = UInt32(m.positions.count); m.positions += c;
            m.uvs += [SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)];
            m.triangles += [b, b + 1, b + 2, b, b + 2, b + 3]
        case .terrain: return o.terrain?.mesh(grid: min(o.terrain!.n, 257))
        default: return nil
        }
        m.computeNormals(); return m
    }
}

/// Binned bounding volume hierarchy. Leaves index into `order`.
struct BVH {
    var nodes: [(lo: V3, hi: V3, left: UInt32, count: UInt32)] = [], order: [Int32]
    init(lo: [V3], hi: [V3], leaf: Int = 4) {
        order = (0..<Int32(lo.count)).map { $0 }; guard !lo.isEmpty else { return }; nodes.reserveCapacity(lo.count);
        nodes.append((.zero, .zero, 0, 0)); var stack = [(0, 0, lo.count, 0)]
        while let (ni, a, b, depth) = stack.popLast() {
            var L = V3(repeating: .infinity), H = -L, cl = L, ch = H;
            for k in a..<b {
                let i = Int(order[k]); L = simd_min(L, lo[i]); H = simd_max(H, hi[i]); let c = lo[i] + hi[i];
                cl = simd_min(cl, c); ch = simd_max(ch, c)
            }
            let e = ch - cl, ax = e.x > e.y ? (e.x > e.z ? 0 : 2) : (e.y > e.z ? 1 : 2)
            // the depth cap keeps both GPU traversal stacks (`st[48]` in Talus.metal) from overflowing
            if b - a <= leaf || (e[ax] <= 0 && b - a <= 32) || depth > 40 {
                nodes[ni] = (L, H, UInt32(a), UInt32(b - a)); continue
            }
            var mid = (a + b) / 2
            if e[ax] > 0 {
                let B = 12;
                var cnt = [Int](repeating: 0, count: B), bl = [V3](repeating: V3(repeating: .infinity), count: B),
                    bh = [V3](repeating: V3(repeating: -.infinity), count: B)
                ; func bin(_ i: Int) -> Int { min(B - 1, Int((lo[i][ax] + hi[i][ax] - cl[ax]) / e[ax] * Float(B))) }
                for k in a..<b {
                    let i = Int(order[k]), q = bin(i); cnt[q] += 1; bl[q] = simd_min(bl[q], lo[i]);
                    bh[q] = simd_max(bh[q], hi[i])
                }
                func area(_ l: V3, _ h: V3) -> Float {
                    let d = simd_max(h - l, .zero); return d.x * d.y + d.y * d.z + d.z * d.x
                }
                var right = [Float](repeating: 0, count: B), l = V3(repeating: .infinity), h = -l, n = 0;
                for q in stride(from: B - 1, to: 0, by: -1) {
                    l = simd_min(l, bl[q]); h = simd_max(h, bh[q]); n += cnt[q];
                    right[q] = n > 0 ? area(l, h) * Float(n) : 0
                }
                l = V3(repeating: .infinity); h = -l; n = 0; var best = Float.infinity, cut = 0;
                for q in 0..<B - 1 {
                    l = simd_min(l, bl[q]); h = simd_max(h, bh[q]); n += cnt[q];
                    if n > 0 && n < b - a {
                        let c = area(l, h) * Float(n) + right[q + 1]; if c < best { best = c; cut = q }
                    }
                }
                var p = a; for k in a..<b where bin(Int(order[k])) <= cut { order.swapAt(p, k); p += 1 };
                if p > a && p < b { mid = p }
            }
            let c = nodes.count; nodes.append((.zero, .zero, 0, 0)); nodes.append((.zero, .zero, 0, 0));
            nodes[ni] = (L, H, UInt32(c), 0); stack.append((c, a, mid, depth + 1));
            stack.append((c + 1, mid, b, depth + 1))
        }
    }
}
