import CoreGraphics
import Foundation
import Metal
import simd

public enum RenderMode: UInt32, CaseIterable, Identifiable {
    case beauty, mask, distance, altitude, objectID
    public var id: UInt32 { rawValue }
    public var label: String { ["Full Color", "Object Mask", "Distance", "Altitude", "Object ID"][Int(rawValue)] }
}
public struct RenderOptions: Equatable {
    public var antialias = true, textures = true, shadows = true, maxDepth = 6
    public init(_ r: RenderSettings = RenderSettings()) {
        textures = r.textures
        shadows = r.shadows
        maxDepth = max(0, min(12, r.maxDepth))
        antialias = r.samples > 1
    }
}
public enum RenderError: LocalizedError {
    case noGPU, shader(String), failed(String)
    public var errorDescription: String? {
        switch self {
        case .noGPU: "This Mac has no usable Metal GPU."
        case .shader(let m): "The renderer could not start: \(m)"
        case .failed(let m): "Rendering failed: \(m)"
        }
    }
}

public final class Renderer {
    public static let shared: Result<Renderer, Error> = Result { try Renderer() }
    public let device: MTLDevice
    let queue: MTLCommandQueue, programs: Programs, resolve: MTLComputePipelineState, sieve: MTLComputePipelineState
    /// Jobs start from several threads and share the caches.
    private let lock = NSLock()
    let cache = GPUScene.Cache()
    private var sparePaths: [PathMemory] = []
    private var pictures: (ids: [UUID], texture: MTLTexture)?

    public init() throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw RenderError.noGPU }
        device = d
        queue = q
        guard
            let url = Bundle.main.url(forResource: "Talus", withExtension: "metal")
                ?? Bundle.module.url(forResource: "Talus", withExtension: "metal")
        else { throw RenderError.shader("shader file missing") }
        do {
            let source = try String(contentsOf: url, encoding: .utf8)
            let library = try d.makeLibrary(source: source, options: nil)
            programs = try Programs(d, source, library)
            sieve = try d.makeComputePipelineState(function: library.makeFunction(name: "sieve")!)
            resolve = try d.makeComputePipelineState(function: library.makeFunction(name: "resolve")!)
        } catch { throw RenderError.shader("\(error)") }
    }
    public func job(
        _ s: Scene, view: View? = nil, width: Int, height: Int, mode: RenderMode = .beauty, time: Double = 0,
        selection: Set<UUID> = [], options: RenderOptions? = nil, block: Int = 1
    ) throws -> Job {
        guard (1...16384).contains(width), (1...16384).contains(height) else {
            throw RenderError.failed("picture size must be between 1 and 16384 pixels")
        }
        return try lock.withLock {
            try Job(
                self, GPUScene(s, selection: selection, cache: cache), view: view ?? View(s.camera), width: width,
                height: height, mode: mode, time: time, options: options ?? RenderOptions(s.render),
                block: block)
        }
    }
    public func image(
        _ s: Scene, view: View? = nil, width: Int, height: Int, samples: Int, mode: RenderMode = .beauty,
        time: Double = 0, selection: Set<UUID> = [], cancelled: () -> Bool = { false }
    ) throws -> CGImage {
        var o = RenderOptions(s.render)
        o.antialias = samples > 1
        let j = try job(
            s, view: view, width: width, height: height, mode: mode, time: time, selection: selection, options: o)
        while j.sample < max(1, samples) {
            if cancelled() { throw CancellationError() }
            try j.step(to: samples, cancelled: cancelled)
        }
        guard let i = j.image else { throw RenderError.failed("no picture was produced") }
        return i
    }

    // MARK: memory for one scene
    /// In the order that `render` in Talus.metal takes them, from index 1.
    func buffers(_ g: GPUScene) throws -> [MTLBuffer] {
        [
            try buffer(g.obj), try buffer(g.mat), try buffer(g.tex), try buffer(g.light), try buffer(g.items),
            try buffer(g.top), try buffer(g.bvh), try buffer(g.vert), try buffer(g.tri), try buffer(g.height),
            try buffer(g.planes),
        ]
    }
    private func buffer<T>(_ a: [T]) throws -> MTLBuffer {
        let n = max(a.count * MemoryLayout<T>.stride, 256)
        guard let b = device.makeBuffer(length: n, options: .storageModeShared) else {
            throw RenderError.failed("not enough memory for this scene")
        }
        a.withUnsafeBytes { if $0.count > 0 { b.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
        return b
    }
    /// Memory for pixels and counters that starts at zero.
    func zeros(_ bytes: Int) throws -> MTLBuffer {
        guard let b = device.makeBuffer(length: bytes, options: .storageModeShared)
        else { throw RenderError.failed("not enough memory for a picture of this size") }
        memset(b.contents(), 0, bytes)
        return b
    }
    /// Jobs hand the memory for their paths on, because a live picture starts many jobs per second.
    func borrowPaths() throws -> PathMemory {
        if let p = lock.withLock({ sparePaths.popLast() }) { return p }
        guard let p = PathMemory(device, paths: Pace.most) else {
            throw RenderError.failed("not enough memory to render")
        }
        return p
    }
    func returnPaths(_ p: PathMemory) { lock.withLock { sparePaths.append(p) } }
    func textures(_ p: [Picture]) throws -> MTLTexture {
        if let c = pictures, c.ids == p.map(\.id) { return c.texture }
        let side = 1024, d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .rgba8Unorm
        d.width = p.isEmpty ? 1 : side
        d.height = d.width
        d.arrayLength = max(1, p.count)
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else {
            throw RenderError.failed("not enough memory for the pictures")
        }
        for (i, picture) in p.enumerated() {
            guard let image = decodeImage(picture.png) else { continue }
            t.replace(
                region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: i, withBytes: pixels(image, side),
                bytesPerRow: side * 4, bytesPerImage: side * side * 4)
        }
        pictures = (p.map(\.id), t)
        return t
    }
}
