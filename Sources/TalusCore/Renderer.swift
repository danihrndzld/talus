import Foundation
import Metal
import simd
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

typealias F4 = SIMD4<Float>
func u4(_ a: UInt32, _ b: UInt32 = 0, _ c: UInt32 = 0, _ d: UInt32 = 0) -> F4 {
    F4(Float(bitPattern: a), Float(bitPattern: b), Float(bitPattern: c), Float(bitPattern: d))
}
func rows(_ m: float4x4) -> [F4] { let t = m.transpose; return [t[0], t[1], t[2]] }
func affineInverse(_ m: float4x4) -> float4x4 {
    var m = m; for i in 0..<3 where length(m[i]) < 1e-6 { m[i][i] += 1e-6 }; return m.inverse
}

public enum RenderMode: UInt32, CaseIterable, Identifiable {
    case beauty, mask, distance, altitude, objectID; public var id: UInt32 { rawValue };
    public var label: String { ["Full Colour", "Object Mask", "Distance", "Altitude", "Object ID"][Int(rawValue)] }
}
public enum Projection: UInt32 { case perspective, orthographic, panorama }
public struct View {
    public var pos: V3, right: V3, up: V3, forward: V3, scale: Float, projection: Projection
    public init(pos: V3, right: V3, up: V3, forward: V3, scale: Float, projection: Projection) {
        self.pos = pos; self.right = right; self.up = up; self.forward = forward; self.scale = scale;
        self.projection = projection
    }
    public init(_ c: Camera, panorama: Bool = false) {
        let q = c.quat;
        self.init(
            pos: c.v.pos, right: q.act(V3(1, 0, 0)), up: q.act(V3(0, 1, 0)), forward: q.act(V3(0, 0, 1)),
            scale: tan(max(1, min(175, c.v.fov)) * deg / 2), projection: panorama ? .panorama : .perspective)
    }
    /// Point in pixels, or nil when behind the camera.
    public func project(_ p: V3, _ size: SIMD2<Float>) -> SIMD2<Float>? {
        let d = p - pos, x = dot(d, right), y = dot(d, up), z = dot(d, forward), asp = size.x / size.y,
            k = projection == .orthographic ? scale : z * scale
        ; if projection != .orthographic && z < 0.05 { return nil };
        return SIMD2((x / (k * asp) + 1) / 2 * size.x, (1 - y / k) / 2 * size.y)
    }
}

/// Flattens a scene into the arrays the shader reads. Mesh trees and terrain pyramids are cached between builds.
public final class GPUScene {
    var obj: [F4] = [], mat: [F4] = [], tex: [F4] = [], light: [F4] = [], items: [SIMD4<UInt32>] = [], top: [F4] = [],
        bvh: [F4] = [], vert: [F4] = [], tri: [SIMD4<UInt32>] = [], height: [Float] = [], planes: [UInt32] = [],
        pictures: [Picture] = []
    var itemCount = 0, uniforms = [F4](), worldTop: Float = 1, worldBottom: Float = 0
    public private(set) var ids: [UUID] = []
    final class Cache { var mesh: [UUID: (Mesh, BVH)] = [:], pyramid: [UUID: (Terrain, [Float])] = [:] }

    init(_ s: Scene, selection: Set<UUID>, cache: Cache) {
        let w = s.worlds(); pictures = Array(s.pictures.prefix(64));
        let picIndex = Dictionary(pictures.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        func matrix(_ x: Xform) -> [F4] {
            var x = x; x.scale = x.scale.replacing(with: 1e-3, where: abs(x.scale) .< 1e-3);
            return rows(
                float4x4(diagonal: F4(1 / x.scale, 1)) * float4x4(x.quat).transpose
                    * {
                        var t = matrix_identity_float4x4; t[3] = F4(-x.pos, 1); return t
                    }())
        }
        func addTexture(_ t: Texture) -> Int32 {
            let i = Int32(tex.count / 41); let pi = t.picture.flatMap { picIndex[$0] };
            let comps = Array(t.components.prefix(3))
            tex.append(u4(UInt32(max(1, comps.count)), UInt32(t.blend1), UInt32(t.blend2), pi != nil ? 1 : 0));
            tex.append(F4(Float(pi ?? 0), t.invertAlpha ? 1 : 0, 0, 0))
            for k in 0..<3 {
                let c = k < comps.count ? comps[k] : TexComponent();
                let n = c.noise, p = c.phase, col = c.colors + [V3](repeating: .zero, count: 3)
                tex.append(u4(UInt32(n.type.rawValue), UInt32(max(1, min(10, n.octaves))), UInt32(n.mode)));
                tex += n.matrix;
                tex.append(
                    F4(
                        Float(bitPattern: UInt32(p.type.rawValue)),
                        Float(bitPattern: UInt32(max(1, min(8, p.octaves)))), Float(bitPattern: UInt32(p.mode)),
                        c.phaseAmount));
                tex += p.matrix
                tex.append(F4(Float(bitPattern: UInt32(c.filter)), c.a, c.b, c.c));
                for q in 0..<3 { tex.append(F4(col[q], 0)) };
                tex.append(
                    F4(
                        Float(bitPattern: UInt32(c.colorMode)),
                        Float(bitPattern: (c.outColor ? 1 : 0) | (c.outAlpha ? 2 : 0) | (c.outBump ? 4 : 0)), c.bump, 0)
                )
            }
            return i
        }
        func addMaterial(_ m: Material) -> UInt32 {
            let i = UInt32(mat.count / 30), v = m.v; let ti = m.slots.map { $0.map { addTexture($0.texture) } ?? -1 }
            func src(_ c: Channel) -> UInt32 {
                let a = UInt32(m.sources[c.rawValue]) & 15; var o: UInt32 = 0;
                for k in 0..<4 where a >> k & 1 == 1 && ti[k] >= 0 { o |= 1 << k }; return o
            }
            mat += [
                F4(v.diffusion, v.ambience, v.specularity, v.metallicity),
                F4(v.bump, v.transparency, v.reflection, v.refraction), F4(v.density, v.edge, v.fuzzy, v.quality),
            ]
            for c in Channel.allCases where c.isColor { mat.append(F4(v[color: c], Float(src(c)))) }
            mat += [
                u4(src(.diffusion), src(.ambience), src(.specularity), src(.metallicity)),
                u4(src(.bump), src(.transparency), src(.reflection), src(.refraction)), u4(src(.density)),
            ]
            let mods: UInt32 =
                (m.additive ? 1 : 0) | (m.distanceBlur ? 2 : 0) | (m.receiveShadows ? 4 : 0) | (m.castShadows ? 8 : 0)
                | (m.selfShadows ? 16 : 0) | (m.blendAltitude ? 32 : 0) | (m.blendDistance ? 64 : 0)
            mat.append(u4(UInt32(m.mode), mods, m.volume ? 1 : 0));
            mat.append(
                u4(
                    UInt32(bitPattern: ti[0]), UInt32(bitPattern: ti[1]), UInt32(bitPattern: ti[2]),
                    UInt32(bitPattern: ti[3])))
            for q in m.slots {
                mat.append(
                    q.map {
                        u4(
                            UInt32($0.mapping),
                            ($0.symmetric ? 1 : 0) | ($0.decal ? 2 : 0) | ($0.centered ? 4 : 0)
                                | ($0.alphaScale ? 8 : 0))
                    } ?? u4(0))
            }
            for q in m.slots { mat += matrix(q?.xf ?? Xform(scale: V3(1, 1, 1))) }
            return i
        }
        // geometry
        var meshRoot: [UUID: UInt32] = [:], lo: [Int: V3] = [:], hi: [Int: V3] = [:], index: [UUID: Int] = [:],
            topY: Float = 1, botY: Float = 0
        func hiddenByParent(_ o: Object) -> Bool {
            var p = o.parent, n = 0;
            while let q = p.flatMap({ s[$0] }), n < 64 { if q.hidden { return true }; p = q.parent; n += 1 };
            return false
        }
        let selected = selection.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) }
        for o in s.objects where !o.hidden && !hiddenByParent(o) {
            if o.kind == .light, let l = o.light {
                let m = w[o.id]!, d = m.dir(V3(0, -1, 0));
                light +=
                    [F4(m.point(.zero), Float(l.kind.rawValue))] + rows(affineInverse(m)) + [
                        F4(l.v.color, l.v.intensity),
                        F4(Float(l.falloff), l.v.range, max(0.001, l.v.softness), l.castShadows ? 1 : 0),
                        F4(
                            Float(bitPattern: UInt32(bitPattern: l.gel.map(addTexture) ?? -1)), 0, l.v.visible,
                            l.volumeShadows ? 1 : 0), F4(length(d) > 1e-6 ? normalize(d) : V3(0, -1, 0), length(d)),
                        .zero,
                    ]
                // spot and parallel cones start at the light, so put the emitter at the top of its box
                if l.kind != .radial { light[light.count - 9] = F4(m.point(V3(0, 0.5, 0)), Float(l.kind.rawValue)) };
                continue
            }
            guard let k = o.kind.gpu else { continue }; let m = w[o.id]!;
            var data: UInt32 = 0, flags: UInt32 = (o.boolean == .negative ? 1 : 0) | (selected.contains(o.id) ? 2 : 0),
                par = F4(o.torusRadius, 0, 1, 0)
            if o.kind == .terrain {
                guard let t = o.terrain else { continue }; data = UInt32(height.count);
                height += Self.pyramid(o.id, t, cache);
                flags |=
                    (t.solid ? 4 : 0) | (t.lattice ? 8 : 0) | (t.smooth ? 32 : 0)
                    | (t.clipLow > 0 || t.clipHigh < 1 ? 16 : 0);
                par = F4(0, t.clipLow, t.clipHigh, Float(t.n))
            }
            if o.kind == .mesh {
                guard let id = o.mesh, let me = s.meshes[id], !me.triangles.isEmpty else { continue }
                if meshRoot[id] == nil {
                    if cache.mesh[id]?.0 != me {
                        let P = me.positions, T = me.triangles; var l = [V3](), h = [V3]();
                        l.reserveCapacity(T.count / 3);
                        for t in stride(from: 0, to: T.count, by: 3) {
                            let a = P[Int(T[t])], b = P[Int(T[t + 1])], c = P[Int(T[t + 2])];
                            l.append(simd_min(a, simd_min(b, c))); h.append(simd_max(a, simd_max(b, c)))
                        }; cache.mesh[id] = (me, BVH(lo: l, hi: h))
                    }
                    let b = cache.mesh[id]!.1, root = UInt32(bvh.count / 2), tb = UInt32(tri.count),
                        vb = UInt32(vert.count / 2)
                    ; meshRoot[id] = root
                    for n in b.nodes {
                        bvh.append(F4(n.lo, Float(bitPattern: n.count == 0 ? n.left + root : n.left + tb)));
                        bvh.append(F4(n.hi, Float(bitPattern: n.count)))
                    }
                    for t in b.order {
                        let j = Int(t) * 3;
                        tri.append(SIMD4(me.triangles[j] + vb, me.triangles[j + 1] + vb, me.triangles[j + 2] + vb, 0))
                    }
                    let uv = me.uvs.count == me.positions.count, nn = me.normals.count == me.positions.count;
                    for i in me.positions.indices {
                        vert.append(F4(me.positions[i], uv ? me.uvs[i].x : me.positions[i].x + 0.5));
                        vert.append(F4(nn ? me.normals[i] : .zero, uv ? me.uvs[i].y : me.positions[i].z + 0.5))
                    }
                }
                data = meshRoot[id]!; if me.smooth { flags |= 32 }
            }
            let i = ids.count; ids.append(o.id); index[o.id] = i;
            let b = s.bounds(o, w), pad = simd_max((b.1 - b.0) * 1e-4, V3(repeating: 1e-4));
            if o.kind != .plane && o.kind != .slab {
                lo[i] = b.0 - pad; hi[i] = b.1 + pad; topY = max(topY, b.1.y); botY = min(botY, b.0.y)
            }
            let mi = addMaterial(o.material); obj += rows(affineInverse(m)) + rows(m);
            obj += [
                u4(k, mi, data, flags), par, F4(b.0, Float(bitPattern: UInt32(i))),
                F4(b.1, Float(bitPattern: UInt32(i + 1))),
            ]
        }
        worldTop = topY; worldBottom = max(botY, -200)
        // boolean groups become one item each; everything else is an item of its own
        var used = Set<UUID>(), entries: [SIMD4<UInt32>] = [], single: [(SIMD4<UInt32>, V3, V3)] = []
        func hasBool(_ g: UUID) -> Bool { s.children(g).contains { $0.boolean != .neutral && !$0.hidden } }
        func inBoolean(_ o: Object) -> Bool {
            o.boolean != .neutral && o.parent.map { s[$0]?.kind == .group && hasBool($0) } ?? false
        }
        var groups: [[SIMD4<UInt32>]] = [], gb: [(V3, V3)] = []
        for g in s.objects where g.kind == .group && !g.hidden && hasBool(g.id) && !inBoolean(g) {
            var out: [SIMD4<UInt32>] = [], slot: UInt32 = 0, L = V3(repeating: .infinity), H = -L, material: UInt32?,
                negs: [Int] = []
            func walk(_ id: UUID, _ me: UInt32) {
                for c in s.children(id) where c.boolean != .neutral && !c.hidden {
                    if c.kind == .group {
                        slot += 1; let sl = min(slot, 31); walk(c.id, sl);
                        out.append(SIMD4(.max, sl, UInt32(c.boolean.rawValue), me))
                    } else if let i = index[c.id], c.kind != .plane, c.kind != .slab {
                        used.insert(c.id); out.append(SIMD4(UInt32(i), 0, UInt32(c.boolean.rawValue), me));
                        if c.boolean == .positive {
                            L = simd_min(L, lo[i]!); H = simd_max(H, hi[i]!);
                            if material == nil { material = UInt32(i) }
                        } else if c.boolean == .negative && !c.transferMaterial {
                            negs.append(i)
                        }
                    }
                }
            }
            walk(g.id, 0);
            if let mt = material {
                for n in negs { obj[n * 10 + 8].w = Float(bitPattern: mt) }; groups.append(out); gb.append((L, H))
            }
        }
        _ = entries;
        for (id, i) in index where !used.contains(id) {
            if let l = lo[i] { single.append((SIMD4(UInt32(i), 0, 0, 0), l, hi[i]!)) } else { planes.append(UInt32(i)) }
        }
        single.sort { $0.0.x < $1.0.x }; planes.sort(); let n = single.count + groups.count; entries = single.map(\.0);
        var off = UInt32(n);
        for g in groups { entries.append(SIMD4(off, UInt32(g.count), 0, 0)); off += UInt32(g.count) }
        let tree = BVH(lo: single.map(\.1) + gb.map(\.0), hi: single.map(\.2) + gb.map(\.1), leaf: 2);
        items = tree.order.map { entries[Int($0)] } + groups.flatMap { $0 }; itemCount = n
        for q in tree.nodes {
            top.append(F4(q.lo, Float(bitPattern: q.left))); top.append(F4(q.hi, Float(bitPattern: q.count)))
        }
        // sky textures
        cloud = (s.sky.cumulusTexture.map(addTexture) ?? -1, s.sky.stratusTexture.map(addTexture) ?? -1)
    }
    var cloud: (Int32, Int32) = (-1, -1)
    var lightCount: Int { light.count / 9 }
    static func pyramid(_ id: UUID, _ t: Terrain, _ cache: Cache) -> [Float] {
        if let c = cache.pyramid[id], c.0.n == t.n, c.0.h == t.h { return c.1 }
        var out = t.h; let n = t.n; var w = n - 1, prev = [SIMD2<Float>](repeating: .zero, count: w * w)
        for y in 0..<w {
            for x in 0..<w {
                let a = t.h[y * n + x], b = t.h[y * n + x + 1], c = t.h[(y + 1) * n + x], d = t.h[(y + 1) * n + x + 1];
                prev[y * w + x] = SIMD2(min(a, b, c, d), max(a, b, c, d))
            }
        }
        while w > 1 {
            let m = (w + 1) / 2; var next = [SIMD2<Float>](repeating: SIMD2(.infinity, -.infinity), count: m * m);
            for y in 0..<w {
                for x in 0..<w {
                    let k = (y / 2) * m + x / 2, v = prev[y * w + x];
                    next[k] = SIMD2(min(next[k].x, v.x), max(next[k].y, v.y))
                }
            }; for v in next { out.append(v.x); out.append(v.y) }; prev = next; w = m
        }
        cache.pyramid[id] = (t, out); return out
    }
    func uniforms(
        _ s: Scene, view: View, width: Int, height: Int, sample: Int, mode: RenderMode, block: Int, time: Double,
        options: RenderOptions
    ) -> [F4] {
        let v = s.sky.v, sun = s.sky.linkSun ? s.camera.quat.act(s.sky.sunDir) : s.sky.sunDir,
            wind = Float(time) * v.windSpeed * 0.05, a = v.windAngle * deg
        ; _ = a
        var flags: UInt32 = sample >= 0 && options.antialias ? 1 : 0; if !options.textures { flags |= 2 };
        if s.render.gamma { flags |= 8 }; if s.render.dither { flags |= 16 }; if options.shadows { flags |= 32 }
        return [
            F4(view.pos, 0), F4(view.right, 0), F4(view.up, 0), F4(view.forward, view.scale),
            u4(UInt32(width), UInt32(height), UInt32(sample), view.projection.rawValue),
            u4(mode.rawValue, flags, UInt32(options.maxDepth), UInt32(block)),
            u4(UInt32(itemCount), UInt32(planes.count), UInt32(lightCount)),
            F4(sun, s.sky.sunOn ? 1 : 0), F4(v.sunColor, v.sunDisc), F4(-sun, v.moonPhase),
            F4(v.skyColor, Float(s.sky.mode)), F4(v.horizonColor, 0), F4(v.haloColor, v.sunGlow),
            F4(v.ambient, v.shadows),
            F4(v.fogAmount, v.fogHeight, v.fogBlend, v.fogTurbulence), F4(v.fogColor, 0),
            F4(v.hazeAmount, v.hazeHeight, v.hazeBlend, 0), F4(v.hazeColor, 0), F4(v.colorPerspective, 400),
            F4(v.cloudCover, v.cloudHeight, max(0.02, v.cloudFrequency), v.cloudAmplitude),
            F4(s.sky.cumulus ? 1 : 0, s.sky.stratus ? 1 : 0, v.cloudTurbulence, wind + v.cloudMorph),
            F4(v.cumulusColor, 0), F4(v.stratusColor, 0),
            F4(v.rainbow, v.rainbowRadius, v.stars, v.comets),
            F4(v.ring, v.ringRadius, s.sky.secondaryRing ? 1 : 0, v.horizonIllusion),
            F4(v.moonSoftness, v.earthshine, v.moonSize, s.sky.volumetricWorld ? v.volumetric : 0),
            u4(UInt32(bitPattern: cloud.0), UInt32(bitPattern: cloud.1), 0, s.sky.linkClouds ? 1 : 0),
            F4(worldTop, worldBottom, Float(time), 3),
        ]
    }
}
public struct RenderOptions: Equatable {
    public var antialias = true, textures = true, shadows = true, maxDepth = 6;
    public init(_ r: RenderSettings = RenderSettings()) {
        textures = r.textures; shadows = r.shadows; maxDepth = max(0, min(12, r.maxDepth)); antialias = r.samples > 1
    }
}
public enum RenderError: LocalizedError {
    case noGPU, shader(String), failed(String);
    public var errorDescription: String? {
        switch self {
        case .noGPU: "This Mac has no usable Metal GPU.";
        case .shader(let m): "The renderer could not start: \(m)";
        case .failed(let m): "Rendering failed: \(m)"
        }
    }
}

public final class Renderer {
    public let device: MTLDevice;
    let queue: MTLCommandQueue, render: MTLComputePipelineState, resolve: MTLComputePipelineState;
    let cache = GPUScene.Cache()
    private var picCache: ([UUID], MTLTexture)?; private let lock = NSLock()  // jobs start from several threads and share the caches
    public static let shared: Result<Renderer, Error> = Result { try Renderer() }
    public init() throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw RenderError.noGPU };
        device = d; queue = q
        guard
            let url = Bundle.main.url(forResource: "Talus", withExtension: "metal")
                ?? Bundle.module.url(forResource: "Talus", withExtension: "metal")
        else { throw RenderError.shader("shader file missing") }
        do {
            let l = try d.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil);
            render = try d.makeComputePipelineState(function: l.makeFunction(name: "render")!);
            resolve = try d.makeComputePipelineState(function: l.makeFunction(name: "resolve")!)
        } catch { throw RenderError.shader("\(error)") }
    }
    private func buffer<T>(_ a: [T]) throws -> MTLBuffer {
        let n = max(a.count * MemoryLayout<T>.stride, 256);
        guard let b = device.makeBuffer(length: n, options: .storageModeShared) else {
            throw RenderError.failed("not enough memory for this scene")
        };
        a.withUnsafeBytes { if $0.count > 0 { b.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) } };
        return b
    }
    private func textures(_ p: [Picture]) throws -> MTLTexture {
        if let c = picCache, c.0 == p.map(\.id) { return c.1 }; let N = 1024, d = MTLTextureDescriptor();
        d.textureType = .type2DArray; d.pixelFormat = .rgba8Unorm; d.width = p.isEmpty ? 1 : N; d.height = d.width;
        d.arrayLength = max(1, p.count); d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else {
            throw RenderError.failed("not enough memory for the pictures")
        }
        for (i, pic) in p.enumerated() {
            guard let im = decodeImage(pic.png) else { continue }; var b = [UInt8](repeating: 0, count: N * N * 4);
            b.withUnsafeMutableBytes { q in
                let c = CGContext(
                    data: q.baseAddress, width: N, height: N, bitsPerComponent: 8, bytesPerRow: N * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!;
                c.draw(im, in: CGRect(x: 0, y: 0, width: N, height: N))
            }
            for k in stride(from: 0, to: b.count, by: 4) where b[k + 3] > 0 && b[k + 3] < 255 {
                let a = Int(b[k + 3]); for q in 0..<3 { b[k + q] = UInt8(min(255, Int(b[k + q]) * 255 / a)) }
            }
            t.replace(
                region: MTLRegionMake2D(0, 0, N, N), mipmapLevel: 0, slice: i, withBytes: b, bytesPerRow: N * 4,
                bytesPerImage: N * N * 4)
        }
        picCache = (p.map(\.id), t); return t
    }
    /// One picture being refined. Call `step` repeatedly; `texture` always holds the latest result.
    public final class Job {
        public let width: Int, height: Int, mode: RenderMode; public let ids: [UUID];
        public private(set) var sample = 0, seconds = 0.0, longest = 0.0; public let texture: MTLTexture
        /// Limits work to a pixel rectangle (region render). Defaults to the whole picture.
        public var region: (x: Int, y: Int, w: Int, h: Int)
        let r: Renderer, scene: Scene, g: GPUScene, view: View, time: Double, options: RenderOptions,
            buffers: [MTLBuffer], pics: MTLTexture, accum: MTLBuffer
        ; var coarse: Int; let useCoarse: Bool
        init(
            _ r: Renderer, _ s: Scene, view: View, width: Int, height: Int, mode: RenderMode, time: Double,
            selection: Set<UUID>, options: RenderOptions, progressive: Bool
        ) throws {
            self.r = r; scene = s; self.view = view; self.width = width; self.height = height; self.mode = mode;
            self.time = time; self.options = options; region = (0, 0, width, height); coarse = progressive ? 16 : 1;
            useCoarse = progressive
            g = GPUScene(s, selection: selection, cache: r.cache); ids = g.ids;
            buffers = [
                try r.buffer(g.obj), try r.buffer(g.mat), try r.buffer(g.tex), try r.buffer(g.light),
                try r.buffer(g.items), try r.buffer(g.top), try r.buffer(g.bvh), try r.buffer(g.vert),
                try r.buffer(g.tri), try r.buffer(g.height), try r.buffer(g.planes),
            ]; pics = try r.textures(g.pictures)
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false);
            d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .shared
            guard let a = r.device.makeBuffer(length: width * height * 16, options: .storageModeShared),
                let t = r.device.makeTexture(descriptor: d)
            else { throw RenderError.failed("not enough memory for a \(width) × \(height) picture") };
            memset(a.contents(), 0, a.length); accum = a; texture = t
        }
        /// Side of a tile in pixels; halves when one takes too long and doubles again when they run fast.
        private var tile = 64, failures = 0
        /// Tests set this to pretend that macOS stopped a submission.
        var interrupt: () -> Bool = { false }
        /// Renders one pass: coarse blocks first (16, 4, then full size), then one more sample per pixel each call.
        public func step(cancelled: () -> Bool = { false }) throws {
            typealias Rect = (x: Int, y: Int, w: Int, h: Int)
            let t0 = Date(), bs = coarse,
                u = g.uniforms(
                    scene, view: view, width: width, height: height, sample: sample, mode: mode, block: bs, time: time,
                    options: options)
            func cut(_ a: Rect) -> [Rect] {
                let n = tile * max(1, min(bs, 8));
                return stride(from: a.y, to: a.y + a.h, by: n).flatMap { y in
                    stride(from: a.x, to: a.x + a.w, by: n).map { x in
                        (x, y, min(n, a.x + a.w - x), min(n, a.y + a.h - y))
                    }
                }
            }
            var todo = Array(cut(region).reversed()), inflight: [(MTLCommandBuffer, Rect)] = []
            while !todo.isEmpty || !inflight.isEmpty {
                if cancelled() { inflight.forEach { $0.0.waitUntilCompleted() }; return }
                // two at a time keeps the GPU busy and still lets the desktop draw in between
                if inflight.count < 2, let a = todo.popLast() {
                    let n = tile * max(1, min(bs, 8)); if a.w > n || a.h > n { todo += cut(a).reversed(); continue }
                    guard let cb = r.queue.makeCommandBuffer(), let e = cb.makeComputeCommandEncoder() else {
                        throw RenderError.failed("GPU queue unavailable")
                    }
                    e.setComputePipelineState(r.render);
                    u.withUnsafeBytes { e.setBytes($0.baseAddress!, length: $0.count, index: 0) };
                    for (i, b) in buffers.enumerated() { e.setBuffer(b, offset: 0, index: i + 1) };
                    e.setBuffer(accum, offset: 0, index: 12); var o = SIMD2<UInt32>(UInt32(a.x), UInt32(a.y));
                    e.setBytes(&o, length: 8, index: 13); e.setTexture(pics, index: 0)
                    e.dispatchThreads(
                        MTLSize(width: (a.w + bs - 1) / bs, height: (a.h + bs - 1) / bs, depth: 1),
                        threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1));
                    e.endEncoding(); cb.commit(); inflight.append((cb, a)); continue
                }
                // a repeated tile is safe: each pixel counts its own samples
                let (cb, a) = inflight.removeFirst();
                if try finished(cb) {
                    let t = cb.gpuEndTime - cb.gpuStartTime; longest = max(longest, t);
                    if t > 0.01 { tile = max(32, tile / 2) } else if t < 0.002 { tile = min(64, tile * 2) }
                } else {
                    tile = max(16, tile / 2); todo.append(a)
                }
            }
            while true {
                guard let cb = r.queue.makeCommandBuffer(), let e = cb.makeComputeCommandEncoder() else {
                    throw RenderError.failed("GPU queue unavailable")
                }
                e.setComputePipelineState(r.resolve);
                u.withUnsafeBytes { e.setBytes($0.baseAddress!, length: $0.count, index: 0) };
                e.setBuffer(accum, offset: 0, index: 12); e.setTexture(texture, index: 0);
                e.dispatchThreads(
                    MTLSize(width: width, height: height, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1));
                e.endEncoding(); cb.commit(); if try finished(cb) { break }
            }
            seconds += Date().timeIntervalSince(t0); if coarse > 1 { coarse = coarse > 4 ? 4 : 1 } else { sample += 1 }
        }
        /// macOS may stop GPU work at any time to keep the screen moving. Waits a little and returns false so the caller sends it again; gives up after 8 failures in a row.
        private func finished(_ cb: MTLCommandBuffer) throws -> Bool {
            cb.waitUntilCompleted(); if cb.error == nil && !interrupt() { failures = 0; return true }
            failures += 1;
            if failures >= 8 { failures = 0; throw RenderError.failed(cb.error?.localizedDescription ?? "interrupted") }
            Thread.sleep(forTimeInterval: 0.005 * Double(1 << failures)); return false
        }
        public func pixel(_ x: Int, _ y: Int) -> SIMD4<Float> {
            accum.contents().bindMemory(to: SIMD4<Float>.self, capacity: width * height)[
                max(0, min(height - 1, y)) * width + max(0, min(width - 1, x))]
        }
        public var image: CGImage? {
            var b = [UInt8](repeating: 255, count: width * height * 4);
            texture.getBytes(&b, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0);
            return CGDataProvider(data: Data(b) as CFData).flatMap {
                CGImage(
                    width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0,
                    decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            }
        }
        public var objectCount: Int { ids.count }
    }
    public func job(
        _ s: Scene, view: View? = nil, width: Int, height: Int, mode: RenderMode = .beauty, time: Double = 0,
        selection: Set<UUID> = [], options: RenderOptions? = nil, progressive: Bool = false
    ) throws -> Job {
        guard (1...16384).contains(width), (1...16384).contains(height) else {
            throw RenderError.failed("picture size must be between 1 and 16384 pixels")
        }; lock.lock(); defer { lock.unlock() }
        return try Job(
            self, s, view: view ?? View(s.camera), width: width, height: height, mode: mode, time: time,
            selection: selection, options: options ?? RenderOptions(s.render), progressive: progressive)
    }
    public func image(
        _ s: Scene, view: View? = nil, width: Int, height: Int, samples: Int, mode: RenderMode = .beauty,
        time: Double = 0, selection: Set<UUID> = [], cancelled: () -> Bool = { false }
    ) throws -> CGImage {
        var o = RenderOptions(s.render); o.antialias = samples > 1;
        let j = try job(
            s, view: view, width: width, height: height, mode: mode, time: time, selection: selection, options: o);
        for _ in 0..<max(1, samples) { if cancelled() { throw CancellationError() }; try j.step(cancelled: cancelled) };
        guard let i = j.image else { throw RenderError.failed("no picture was produced") }; return i
    }
}
public func decodeImage(_ d: Data) -> CGImage? {
    CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
}
public func encode(_ i: CGImage, as t: UTType) -> Data? {
    let d = NSMutableData();
    guard let o = CGImageDestinationCreateWithData(d, t.identifier as CFString, 1, nil) else { return nil };
    CGImageDestinationAddImage(o, i, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary);
    return CGImageDestinationFinalize(o) ? d as Data : nil
}
