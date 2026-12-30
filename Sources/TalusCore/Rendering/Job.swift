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
        private let buffers: [MTLBuffer], pictures: MTLTexture, accum: MTLBuffer, features: Features
        /// The lists of paths between the kernels, and how many of them a round has.
        private let queues: [MTLBuffer], lists: Int
        /// The sum of every second sample, to see how much the colour still depends on the samples chosen.
        private var odd: MTLBuffer?
        /// The pixels that still change, as numbers counted row by row. Before the first check, all of them.
        private var left: (pixels: MTLBuffer, count: Int)?
        private var pace: Pace, failures = 0
        /// Rays in one call of `step`, so a very large picture still shows progress.
        static let mostRays = 1 << 26
        /// A pixel is done when its colour is this close to the final one, by the estimate of the shader. One step of a screen is 1/255.
        static let limit: Float = 1.0 / 255
        /// Tests turn this off to give every pixel every sample.
        var settles = true
        /// Tests set this to pretend that macOS stopped a submission.
        var interrupt: () -> Bool = { false }

        init(
            _ r: Renderer, _ g: GPUScene, view: View, width: Int, height: Int, mode: RenderMode, time: Double,
            options: RenderOptions, block: Int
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
            coarse = max(1, block)
            buffers = try r.buffers(g)
            pictures = try r.textures(g.pictures)
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .shared
            guard let t = r.device.makeTexture(descriptor: d) else {
                throw RenderError.failed("not enough memory for a \(width) × \(height) picture")
            }
            accum = try r.zeros(width * height * 16)
            lists = Kernel.lists(lights: g.lightCount)
            let bytes = Pace.mostRounds * lists * 16
            queues = [try r.zeros(bytes), try r.zeros(bytes)]
            features = g.features
            pace = Pace(steps: features.has(.volumes, .beams, .hazySun))
            texture = t
        }
        /// Renders one pass: coarse blocks first (the given size, 4, then full size), then one more sample per pixel each call.
        /// With a goal, a call adds more samples as the picture gets better, up to that number. From then on the pixels that no longer change are left out, so the last samples all go to edges and fine detail.
        public func step(to goal: Int = 0, cancelled: () -> Bool = { false }) throws {
            let start = Date(), enough = Self.mostRays / max(1, left?.count ?? region.w * region.h)
            let more = coarse > 1 ? 1 : max(1, min(goal - sample, sample, 8 - sample % 8, enough))
            if goal >= 16 && odd == nil && settles && mode != .objectID { odd = try r.zeros(width * height * 16) }
            let uniforms = g.uniforms(
                Pass(
                    view: view, width: width, height: height, sample: sample, mode: mode, time: time, options: options,
                    block: coarse))
            guard try trace(uniforms, more, cancelled) else { return }
            if coarse > 1 { coarse = coarse > 4 ? 4 : 1 } else { sample += more }
            if sample > 0 && sample % 8 == 0 && sample < goal && odd != nil {
                try sieve(uniforms)
                if left?.count == 0 { sample = goal }
            }
            repeat {} while try !finished(resolve(uniforms))
            seconds += Date().timeIntervalSince(start)
        }
        /// Follows one path for each sample of each pixel. The GPU keeps `pace.paths` of them going; each submission takes them a few rounds further. Returns false when cancelled.
        private func trace(_ uniforms: [F4], _ samples: Int, _ cancelled: () -> Bool) throws -> Bool {
            func blocks(_ n: Int) -> Int { (n + 8 * coarse - 1) / (8 * coarse) }
            let pixels = left?.count ?? blocks(region.w) * blocks(region.h) * 64, rays = pixels * samples
            let memory = try r.borrowPaths()
            defer { r.returnPaths(memory) }
            let counts = try r.zeros(8), next = counts.contents().bindMemory(to: UInt32.self, capacity: 2)
            let (programs, parts) = r.programs.best(features, compile: sample > 0)
            let kernels = Kernel.order(parts, lights: g.shining, onlySeen: mode != .beauty)
            // Each submission reads the paths that the last one wrote, and writes them somewhere else. So work that macOS stopped can be sent again.
            // It takes over the paths `before` it and may add more.
            func prepare(_ turn: Int, _ before: Int) throws -> (
                work: MTLCommandBuffer, rounds: Int, before: Int, paths: Int
            ) {
                let queues = queues[turn % 2], paths = max(before, min(pace.paths, (rays + 63) / 64 * 64))
                let rounds = pace.rounds(for: paths)
                Self.clear(queues, rounds * lists)
                let work = try encode(uniforms) { e in
                    chunk(e, SIMD4(UInt32(rays), 0, left == nil ? 0 : 1, odd == nil ? 0 : 1))
                    for (i, b) in buffers.enumerated() { e.setBuffer(b, offset: 0, index: i + 1) }
                    let kept = [memory.kept[turn % 2], memory.kept[(turn + 1) % 2]]
                    for (i, b) in ([left?.pixels ?? accum, odd ?? accum, counts] + kept).enumerated() {
                        e.setBuffer(b, offset: 0, index: 14 + i)
                    }
                    for (i, b) in memory.rest.enumerated() { e.setBuffer(b, offset: 0, index: 21 + i) }
                    e.setTexture(pictures, index: 0)
                    for round in 0..<rounds {
                        var pass = SIMD4(UInt32(pixels), UInt32(before), UInt32(paths), UInt32(round))
                        e.setBytes(&pass, length: 16, index: 19)
                        e.setBuffer(queues, offset: round * lists * 16, index: 20)
                        for (kernel, light) in kernels {
                            var which = light
                            e.setBytes(&which, length: 4, index: 25)
                            e.setComputePipelineState(programs[kernel]!)
                            let group = MTLSize(width: 64, height: 1, depth: 1)
                            if let list = kernel.list(light) {
                                for step in 0..<(kernel == .tint ? Kernel.crossings : 1) {
                                    if kernel == .tint {
                                        var crossing = UInt32(step)
                                        e.setBytes(&crossing, length: 4, index: 26)
                                    }
                                    let offset = (round * lists + list + step) * 16
                                    e.dispatchThreadgroups(
                                        indirectBuffer: queues, indirectBufferOffset: offset,
                                        threadsPerThreadgroup: group)
                                }
                            } else {
                                e.dispatchThreads(
                                    MTLSize(width: paths, height: 1, depth: 1), threadsPerThreadgroup: group)
                            }
                        }
                    }
                }
                return (work, rounds, before, paths)
            }
            var started = 0, turn = 0, going = true, now = try prepare(0, 0)
            while going {
                if cancelled() { return false }
                (next[0], next[1]) = (UInt32(started), 0)
                now.work.commit()
                // while the GPU works, so it does not wait for the next one
                let after = try prepare(turn + 1, now.paths)
                guard try finished(now.work) else {
                    // following paths again is safe: each pixel counts its own samples
                    pace.stopped()
                    now = try prepare(turn, now.before)
                    continue
                }
                let took = now.work.gpuEndTime - now.work.gpuStartTime
                longest = max(longest, took)
                if started < rays { pace.took(took, rounds: now.rounds, paths: now.paths) }
                started = min(rays, Int(next[0]))
                going = started < rays || next[1] != 0
                turn += 1
                now = after
            }
            return true
        }
        /// Every list starts out empty: no group of threads, times 1, times 1, no path.
        private static func clear(_ queues: MTLBuffer, _ lists: Int) {
            queues.contents().bindMemory(to: SIMD4<UInt32>.self, capacity: lists)
                .update(repeating: SIMD4(0, 1, 1, 0), count: lists)
        }
        private func chunk(_ e: MTLComputeCommandEncoder, _ work: SIMD4<UInt32>) {
            var c = [SIMD4(UInt32(region.x), UInt32(region.y), UInt32(region.w), UInt32(region.h)), work]
            e.setBytes(&c, length: 32, index: 13)
        }
        /// Lists the pixels that still change.
        private func sieve(_ uniforms: [F4]) throws {
            let pixels = try left?.pixels ?? r.zeros(width * height * 4), count = try r.zeros(4)
            var limit = Self.limit
            repeat {
                count.contents().storeBytes(of: 0, as: UInt32.self)
            } while try !finished(
                encode(uniforms) {
                    $0.setComputePipelineState(r.sieve)
                    chunk($0, .zero)
                    $0.setBuffer(pixels, offset: 0, index: 14)
                    $0.setBuffer(odd, offset: 0, index: 15)
                    $0.setBuffer(count, offset: 0, index: 16)
                    $0.setBytes(&limit, length: 4, index: 17)
                    $0.setThreadgroupMemoryLength(256, index: 0)
                    $0.dispatchThreads(
                        MTLSize(width: region.w, height: region.h, depth: 1),
                        threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
                })
            left = (pixels, Int(count.contents().load(as: UInt32.self)))
        }
        /// Turns the sums of all samples into the picture.
        private func resolve(_ uniforms: [F4]) throws -> MTLCommandBuffer {
            try encode(uniforms) {
                $0.setComputePipelineState(r.resolve)
                $0.setTexture(texture, index: 0)
                $0.dispatchThreads(
                    MTLSize(width: width, height: height, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            }
        }
        private func encode(_ uniforms: [F4], _ kernels: (MTLComputeCommandEncoder) -> Void) throws -> MTLCommandBuffer
        {
            guard let work = r.queue.makeCommandBuffer(), let e = work.makeComputeCommandEncoder() else {
                throw RenderError.failed("GPU queue unavailable")
            }
            uniforms.withUnsafeBytes { e.setBytes($0.baseAddress!, length: $0.count, index: 0) }
            e.setBuffer(accum, offset: 0, index: 12)
            kernels(e)
            e.endEncoding()
            return work
        }
        /// macOS may stop GPU work at any time to keep the screen moving. Waits a little and returns false so the caller sends it again; gives up after 8 failures in a row.
        private func finished(_ work: MTLCommandBuffer) throws -> Bool {
            if work.status == .notEnqueued { work.commit() }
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
