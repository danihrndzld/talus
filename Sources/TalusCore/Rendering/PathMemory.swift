import Metal

/// The memory for the paths that a job follows at the same time. The structs in Talus.metal say what is in it.
struct PathMemory {
    /// The paths, once to read and once to write.
    let kept: [MTLBuffer]
    /// In the order that Talus.metal takes them: what each ray hit, how the surface takes light, the lists, and light on its way.
    let rest: [MTLBuffer]
    init?(_ d: MTLDevice, paths: Int) {
        func buffers(_ bytes: [Int]) -> [MTLBuffer] {
            bytes.compactMap { d.makeBuffer(length: paths * $0, options: .storageModePrivate) }
        }
        kept = buffers([276, 276])
        rest = buffers([88, 48, 7 * 4, 64])
        if kept.count + rest.count < 6 { return nil }
    }
}
