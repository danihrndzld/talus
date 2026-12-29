import Foundation
import simd

typealias Box = (lo: V3, hi: V3)
let emptyBox: Box = (V3(repeating: .infinity), V3(repeating: -.infinity))
func union(_ a: Box, _ b: Box) -> Box { (simd_min(a.lo, b.lo), simd_max(a.hi, b.hi)) }

/// Flattens a scene into the arrays the shader reads. Mesh trees and terrain pyramids are cached between builds.
public final class GPUScene {
    /// Rows per record. Talus.metal uses the same numbers.
    static let textureRows = 41, materialRows = 30, lightRows = 9, objectRows = 10
    final class Cache { var mesh: [UUID: (Mesh, BVH)] = [:], pyramid: [UUID: (Terrain, [Float])] = [:] }

    var obj: [F4] = [], mat: [F4] = [], tex: [F4] = [], light: [F4] = [], items: [SIMD4<UInt32>] = [], top: [F4] = []
    var bvh: [F4] = [], vert: [F4] = [], tri: [SIMD4<UInt32>] = [], height: [Float] = [], planes: [UInt32] = []
    let pictures: [Picture]
    var itemCount = 0, worldTop: Float = 1, worldBottom: Float = 0, cloud: (Int32, Int32) = (-1, -1)
    public private(set) var ids: [UUID] = []
    var lightCount: Int { light.count / Self.lightRows }

    let scene: Scene, worlds: [UUID: float4x4], cache: Cache, pictureIndex: [UUID: Int]
    private let selected: Set<UUID>
    /// Where each object went: its number, and the space it fills. Planes and slabs have no end, so they have no box.
    var index: [UUID: Int] = [:], boxes: [Int: Box] = [:], meshRoot: [UUID: UInt32] = [:]

    init(_ s: Scene, selection: Set<UUID>, cache: Cache) {
        scene = s
        worlds = s.worlds()
        self.cache = cache
        pictures = Array(s.pictures.prefix(64))
        pictureIndex = Dictionary(pictures.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        selected = selection.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) }
        for o in s.objects where !o.hidden && !hiddenByParent(o) { add(o) }
        worldBottom = max(worldBottom, -200)
        addItems()
        cloud = (s.sky.cumulusTexture.map(addTexture) ?? -1, s.sky.stratusTexture.map(addTexture) ?? -1)
    }
    private func hiddenByParent(_ o: Object) -> Bool {
        var parent = o.parent, steps = 0
        while let p = parent.flatMap({ scene[$0] }), steps < 64 {
            if p.hidden { return true }
            parent = p.parent
            steps += 1
        }
        return false
    }
    private func add(_ o: Object) {
        if o.kind == .light, let l = o.light { return addLight(l, worlds[o.id]!) }
        guard let kind = o.kind.gpu, let shape = shape(of: o) else { return }
        let m = worlds[o.id]!, i = ids.count, b: Box = scene.bounds(o, worlds)
        ids.append(o.id)
        index[o.id] = i
        if o.kind != .plane && o.kind != .slab {
            let pad = simd_max((b.hi - b.lo) * 1e-4, V3(repeating: 1e-4))
            boxes[i] = (b.lo - pad, b.hi + pad)
            worldTop = max(worldTop, b.hi.y)
            worldBottom = min(worldBottom, b.lo.y)
        }
        let look = flags(
            o.boolean == .negative, selected.contains(o.id), shape.solid, shape.lattice, shape.clipped, shape.smooth)
        let material = addMaterial(o.material)
        obj += rows(affineInverse(m)) + rows(m)
        obj += [u4(kind, material, shape.data, look), shape.size, F4(b.lo, bits(i)), F4(b.hi, bits(i + 1))]
    }

    // MARK: shapes
    private struct Shape {
        /// Where its heights or its tree start.
        var data: UInt32 = 0
        var size: F4, solid = false, lattice = false, clipped = false, smooth = false
    }
    private func shape(of o: Object) -> Shape? {
        switch o.kind {
        case .terrain: o.terrain.map { terrainShape(o.id, $0) }
        case .mesh: meshShape(o)
        default: Shape(size: F4(o.torusRadius, 0, 1, 0))
        }
    }
    private func terrainShape(_ id: UUID, _ t: Terrain) -> Shape {
        let start = UInt32(height.count)
        height += Self.pyramid(id, t, cache)
        return Shape(
            data: start, size: F4(0, t.clipLow, t.clipHigh, Float(t.n)), solid: t.solid, lattice: t.lattice,
            clipped: t.clipLow > 0 || t.clipHigh < 1, smooth: t.smooth)
    }
    private func meshShape(_ o: Object) -> Shape? {
        guard let id = o.mesh, let m = scene.meshes[id], !m.triangles.isEmpty else { return nil }
        let root = meshRoot[id] ?? addMesh(id, m)
        meshRoot[id] = root
        return Shape(data: root, size: F4(o.torusRadius, 0, 1, 0), smooth: m.smooth)
    }
    private func addMesh(_ id: UUID, _ m: Mesh) -> UInt32 {
        if cache.mesh[id]?.0 != m { cache.mesh[id] = (m, BVH(m)) }
        let tree = cache.mesh[id]!.1
        let root = UInt32(bvh.count / 2), firstTriangle = UInt32(tri.count), firstVertex = UInt32(vert.count / 2)
        for n in tree.nodes {
            bvh.append(F4(n.lo, bits(n.left + (n.count == 0 ? root : firstTriangle))))
            bvh.append(F4(n.hi, bits(n.count)))
        }
        for t in tree.order {
            let j = Int(t) * 3, corner = SIMD3(m.triangles[j], m.triangles[j + 1], m.triangles[j + 2]) &+ firstVertex
            tri.append(SIMD4(corner, 0))
        }
        let hasUV = m.uvs.count == m.positions.count, hasNormals = m.normals.count == m.positions.count
        for (i, p) in m.positions.enumerated() {
            let uv = hasUV ? m.uvs[i] : SIMD2(p.x + 0.5, p.z + 0.5)
            vert.append(F4(p, uv.x))
            vert.append(F4(hasNormals ? m.normals[i] : .zero, uv.y))
        }
        return root
    }
    private func addLight(_ l: Light, _ m: float4x4) {
        let down = m.dir(V3(0, -1, 0)), size = length(down)
        // spot and parallel cones start at the light, so the emitter goes to the top of its box
        let from = m.point(l.kind == .radial ? .zero : V3(0, 0.5, 0))
        light.append(F4(from, Float(l.kind.rawValue)))
        light += rows(affineInverse(m))
        light.append(F4(l.v.color, l.v.intensity))
        light.append(F4(Float(l.falloff), l.v.range, max(0.001, l.v.softness), l.castShadows ? 1 : 0))
        light.append(F4(bits(l.gel.map(addTexture) ?? -1), 0, l.v.visible, l.volumeShadows ? 1 : 0))
        light.append(F4(size > 1e-6 ? normalize(down) : V3(0, -1, 0), size))
        light.append(.zero)
    }
    /// The heights, then the lowest and highest of every 2 × 2, 4 × 4… cells, so rays can skip empty space.
    static func pyramid(_ id: UUID, _ t: Terrain, _ cache: Cache) -> [Float] {
        if let c = cache.pyramid[id], c.0.n == t.n, c.0.h == t.h { return c.1 }
        var out = t.h, w = t.n - 1, level = lowestAndHighest(t)
        while w > 1 {
            let m = (w + 1) / 2
            var next = [SIMD2<Float>](repeating: SIMD2(.infinity, -.infinity), count: m * m)
            for y in 0..<w {
                for x in 0..<w {
                    let k = (y / 2) * m + x / 2, v = level[y * w + x]
                    next[k] = SIMD2(min(next[k].x, v.x), max(next[k].y, v.y))
                }
            }
            for v in next { out += [v.x, v.y] }
            level = next
            w = m
        }
        cache.pyramid[id] = (t, out)
        return out
    }
    private static func lowestAndHighest(_ t: Terrain) -> [SIMD2<Float>] {
        let n = t.n
        var out: [SIMD2<Float>] = []
        out.reserveCapacity((n - 1) * (n - 1))
        for y in 0..<n - 1 {
            for x in 0..<n - 1 {
                let k = y * n + x, a = t.h[k], b = t.h[k + 1], c = t.h[k + n], d = t.h[k + n + 1]
                out.append(SIMD2(min(a, b, c, d), max(a, b, c, d)))
            }
        }
        return out
    }
}
