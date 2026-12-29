import CoreGraphics
import Foundation
import Metal
import simd

extension Renderer {
    /// One picture being refined. Call `step` repeatedly; `texture` always holds the latest result.
    public final class Job {
        public let width: Int, height: Int, mode: RenderMode, ids: [UUID], texture: MTLTexture
        public private(set) var sample = 0, seconds = 0.0, longest = 0.0
        /// Limits work to a pixel rectangle (region render). Defaults to the whole picture.
        public var region: (x: Int, y: Int, w: Int, h: Int)
        /// Side of the blocks of this pass. The preview shrinks them; `sample` counts only full-size passes.
        private var coarse: Int
        private let r: Renderer, g: GPUScene, view: View, time: Double, options: RenderOptions
        private let buffers: [MTLBuffer], pictures: MTLTexture, accum: MTLBuffer
        private var tile = TileSize(), failures = 0
        /// Tests set this to pretend that macOS stopped a submission.
        var interrupt: () -> Bool = { false }

        init(
            _ r: Renderer, _ g: GPUScene, view: View, width: Int, height: Int, mode: RenderMode, time: Double,
            options: RenderOptions, progressive: Bool
        ) throws {
            self.r = r
            self.g = g
            self.view = view
            self.width = width
            self.height = height
            self.mode = mode
            self.time = time
            self.options = options
            ids = g.ids
            region = (0, 0, width, height)
            coarse = progressive ? 16 : 1
            buffers = try r.buffers(g)
            pictures = try r.textures(g.pictures)
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .shared
            guard let a = r.device.makeBuffer(length: width * height * 16, options: .storageModeShared),
                let t = r.device.makeTexture(descriptor: d)
            else { throw RenderError.failed("not enough memory for a \(width) × \(height) picture") }
            memset(a.contents(), 0, a.length)
            accum = a
            texture = t
        }
        /// Renders one pass: coarse blocks first (16, 4, then full size), then one more sample per pixel each call.
        public func step(cancelled: () -> Bool = { false }) throws {
            let start = Date()
            let uniforms = g.uniforms(
                Pass(
                    view: view, width: width, height: height, sample: sample, mode: mode, time: time, options: options,
                    block: coarse))
            guard try trace(uniforms, cancelled) else { return }
            repeat {} while try !finished(resolve(uniforms))
            seconds += Date().timeIntervalSince(start)
            if coarse > 1 { coarse = coarse > 4 ? 4 : 1 } else { sample += 1 }
        }
        /// Sends the region tile by tile. Returns false when cancelled.
        private func trace(_ uniforms: [F4], _ cancelled: () -> Bool) throws -> Bool {
            var side: Int { tile.side(block: coarse) }
            var todo = Tile(x: region.x, y: region.y, w: region.w, h: region.h).cut(side)
            var sent: [(MTLCommandBuffer, Tile)] = []
            while !todo.isEmpty || !sent.isEmpty {
                if cancelled() {
                    sent.forEach { $0.0.waitUntilCompleted() }
                    return false
                }
                // two at a time keeps the GPU busy and still lets the desktop draw in between
                if sent.count < 2, let t = todo.popLast() {
                    if t.w > side || t.h > side { todo += t.cut(side) } else { sent.append((try send(t, uniforms), t)) }
                    continue
                }
                let (work, t) = sent.removeFirst()
                if try finished(work) {
                    let took = work.gpuEndTime - work.gpuStartTime
                    longest = max(longest, took)
                    tile.took(took)
                } else {
                    // a repeated tile is safe: each pixel counts its own samples
                    tile.stopped()
                    todo.append(t)
                }
            }
            return true
        }
        private func send(_ t: Tile, _ uniforms: [F4]) throws -> MTLCommandBuffer {
            try submit(r.render, uniforms, width: (t.w + coarse - 1) / coarse, height: (t.h + coarse - 1) / coarse) {
                for (i, b) in buffers.enumerated() { $0.setBuffer(b, offset: 0, index: i + 1) }
                var origin = SIMD2(UInt32(t.x), UInt32(t.y))
                $0.setBytes(&origin, length: 8, index: 13)
                $0.setTexture(pictures, index: 0)
            }
        }
        /// Turns the sums of all samples into the picture.
        private func resolve(_ uniforms: [F4]) throws -> MTLCommandBuffer {
            try submit(r.resolve, uniforms, width: width, height: height) { $0.setTexture(texture, index: 0) }
        }
        private func submit(
            _ program: MTLComputePipelineState, _ uniforms: [F4], width: Int, height: Int,
            _ inputs: (MTLComputeCommandEncoder) -> Void
        ) throws -> MTLCommandBuffer {
            guard let work = r.queue.makeCommandBuffer(), let e = work.makeComputeCommandEncoder() else {
                throw RenderError.failed("GPU queue unavailable")
            }
            e.setComputePipelineState(program)
            uniforms.withUnsafeBytes { e.setBytes($0.baseAddress!, length: $0.count, index: 0) }
            e.setBuffer(accum, offset: 0, index: 12)
            inputs(e)
            e.dispatchThreads(
                MTLSize(width: width, height: height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            e.endEncoding()
            work.commit()
            return work
        }
        /// macOS may stop GPU work at any time to keep the screen moving. Waits a little and returns false so the caller sends it again; gives up after 8 failures in a row.
        private func finished(_ work: MTLCommandBuffer) throws -> Bool {
            work.waitUntilCompleted()
            if work.error == nil && !interrupt() {
                failures = 0
                return true
            }
            failures += 1
            if failures >= 8 {
                failures = 0
                throw RenderError.failed(work.error?.localizedDescription ?? "interrupted")
            }
            Thread.sleep(forTimeInterval: 0.005 * Double(1 << failures))
            return false
        }
        /// Sum of the samples of a pixel; w counts them.
        public func pixel(_ x: Int, _ y: Int) -> SIMD4<Float> {
            accum.contents().bindMemory(to: SIMD4<Float>.self, capacity: width * height)[
                max(0, min(height - 1, y)) * width + max(0, min(width - 1, x))]
        }
        public var image: CGImage? {
            var b = [UInt8](repeating: 255, count: width * height * 4)
            texture.getBytes(&b, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            return TalusCore.image(b, width, height)
        }
        public var objectCount: Int { ids.count }
    }
}
