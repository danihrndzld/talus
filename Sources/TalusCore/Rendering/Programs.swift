import Foundation
import Metal

/// What a scene uses, one bit each. Talus.metal reads the same bits from its function constants.
struct Features: Hashable {
    var shapes: UInt32 = 0, parts: UInt32 = 0, noises: UInt32 = 0, mixes: UInt32 = 0, slots: UInt32 = 0
    enum Part: UInt32 {
        case solids = 1, volumes = 2, lights = 4, beams = 8, hazySun = 16, pictures = 32, bump = 64, cumulus = 128
        case stratus = 256, cloudTextures = 512, night = 1024, ring = 2048, rainbow = 4096, fog = 8192
        case textures = 16384, modes = 32768, layers = 65536, phase = 131072, clear = 262144
        case gels = 524288, specks = 1_048_576, lattices = 2_097_152, walls = 4_194_304
        case filterTextures = 8_388_608, filterTree = 16_777_216
    }
    /// What the general programs have.
    static let all = Features(shapes: .max, parts: .max, noises: .max, mixes: .max, slots: .max)
    func has(_ any: Part...) -> Bool { any.contains { parts & $0.rawValue != 0 } }
    mutating func add(_ p: Part, when used: Bool) { if used { parts |= p.rawValue } }
    mutating func add(noise n: F4) {
        noises |= 1 << min(26, n.x.bitPattern)
        mixes |= 1 << min(13, n.z.bitPattern)
    }
}
extension GPUScene {
    var features: Features {
        var f = Features()
        let sky = scene.sky, v = sky.v
        func rows(_ a: [F4], _ n: Int) -> [ArraySlice<F4>] {
            stride(from: 0, to: a.count, by: n).map { a[$0..<$0 + n] }
        }
        for o in rows(obj, Self.objectRows) {
            let r = o[o.startIndex + 6]
            f.shapes |= 1 << r.x.bitPattern
            f.add(.clear, when: r.w.bitPattern & Self.clear != 0)
            f.add(.lattices, when: r.w.bitPattern & Self.lattice != 0)
            f.add(.walls, when: r.w.bitPattern & Self.solid != 0)
        }
        for m in rows(mat, Self.materialRows) {
            let i = m.startIndex, kind = m[i + 12]
            f.add(.modes, when: kind.x.bitPattern != 0)
            f.add(.volumes, when: kind.z.bitPattern != 0)
            for k in 0..<4 where Int32(bitPattern: m[i + 13][k].bitPattern) >= 0 { f.slots |= 1 << UInt32(k) }
            f.add(.bump, when: m[i + 10].x.bitPattern != 0 && m[i + 1].x != 0)
            // Only transparency, transparent colour and density can change the light passing through.
            f.add(.filterTextures, when: m[i + 10].y.bitPattern != 0 || m[i + 7].w != 0 || m[i + 11].x.bitPattern != 0)
        }
        for t in rows(tex, Self.textureRows) {
            let i = t.startIndex, layers = Int(t[i].x.bitPattern)
            f.add(.textures, when: true)
            f.add(.pictures, when: t[i].w.bitPattern == 1)
            f.add(.layers, when: layers > 1)
            for c in (0..<layers).map({ i + 2 + $0 * Self.componentRows }) {
                f.add(noise: t[c])
                f.add(.specks, when: t[c + 12].x.bitPattern == 4)
                if t[c + 4].w != 0 {
                    f.add(.phase, when: true)
                    f.add(noise: t[c + 4])
                }
            }
        }
        f.add(.solids, when: items.prefix(itemCount).contains { $0.y != 0 })
        f.add(.filterTree, when: f.has(.clear) && (f.has(.solids) || needsFilterTree))
        f.add(.lights, when: lightCount > 0)
        f.add(.beams, when: rows(light, Self.lightRows).contains { $0[$0.startIndex + 6].z > 0 })
        f.add(
            .gels,
            when: rows(light, Self.lightRows).contains { Int32(bitPattern: $0[$0.startIndex + 6].x.bitPattern) >= 0 })
        f.add(.hazySun, when: sky.volumetricWorld && v.volumetric > 0)
        f.add(.cumulus, when: sky.cumulus)
        f.add(.stratus, when: sky.stratus)
        f.add(.cloudTextures, when: cloud.0 >= 0 || cloud.1 >= 0)
        f.add(.night, when: v.stars > 0 || v.comets > 0)
        f.add(.ring, when: v.ring > 0)
        f.add(.rainbow, when: v.rainbow > 0)
        f.add(.fog, when: v.fogAmount > 0)
        // the moon, the fog and the clouds bring noise of their own: soft, smooth and ridged
        f.noises |= 1 | 2 | 16
        f.mixes |= 1 | 8
        return f
    }
    /// A short list is cheaper to search directly. When clear objects overlap, keep the tree's order for ties.
    private var needsFilterTree: Bool {
        if itemCount > 8 { return true }
        var glass: [Box] = []
        for item in items.prefix(itemCount) where item.z & Self.clear != 0 {
            guard let box = boxes[Int(item.x)] else { return true }
            if glass.contains(where: { all($0.lo .<= box.hi) && all(box.lo .<= $0.hi) }) { return true }
            glass.append(box)
        }
        return false
    }
}

/// The kernels of Talus.metal that follow the paths, in the order they run in each round.
enum Kernel: String, CaseIterable {
    case aim, trace, beams, mist, outside, paint, cover, lamp, shadow, tint
    /// The list of paths that the kernel works through; `aim` takes every path. Every light has lists of its own.
    func list(_ light: Int32) -> Int? {
        switch self {
        case .aim: nil
        case .trace, .beams: 0
        case .paint: 1
        case .outside: 2
        case .mist: 3
        case .cover, .lamp: 4
        case .shadow: 5 + (1 + Self.crossings) * Int(light + 2)
        case .tint: 6 + (1 + Self.crossings) * Int(light + 2)
        }
    }
    /// How many lists that makes. The sun and the moon come on top of the lights.
    static func lists(lights: Int) -> Int { 5 + (1 + crossings) * (lights + 2) }
    static let crossings = 6

    /// The kernels of one round. Masks and maps only need to know what the camera sees.
    static func order(_ f: Features, lights: [Int32], onlySeen: Bool) -> [(Kernel, light: Int32)] {
        if onlySeen { return [(.aim, 0), (.trace, 0)] }
        let perLight: [Kernel] = [.lamp, .shadow, .tint].filter { $0.needed(for: f) }
        let once: [Kernel] = [.aim, .trace, .beams, .mist, .outside, .paint, .cover].filter { $0.needed(for: f) }
        return once.map { ($0, 0) } + lights.flatMap { l in perLight.map { ($0, l) } }
    }
    func needed(for f: Features) -> Bool {
        switch self {
        case .beams: return f.has(.beams, .hazySun)
        case .mist: return f.has(.volumes)
        case .cover: return f.has(.cumulus, .stratus)
        case .tint: return f.has(.clear)
        default: return true
        }
    }
}

/// The ray tracer, compiled for what each scene uses. The compiler leaves the rest out, and the small programs run faster. While they compile, the general ones draw the same picture.
final class Programs {
    typealias Set = [Kernel: MTLComputePipelineState]
    let general: Set
    private let device: MTLDevice, source: String, lock = NSLock()
    private var small: [Features: Set] = [:], started = Swift.Set<Features>()
    /// Without `NOINLINE`, which the general program needs to compile in half a second and not in 15.
    private lazy var inlined: MTLLibrary? = {
        let o = MTLCompileOptions()
        o.preprocessorMacros = ["NOINLINE": "" as NSString]
        return try? device.makeLibrary(source: source, options: o)
    }()

    init(_ device: MTLDevice, _ source: String, _ library: MTLLibrary) throws {
        self.device = device
        self.source = source
        general = try Self.compile(device, library, MTLFunctionConstantValues(), Kernel.allCases)
    }
    /// The programs for these features if they are ready, or else the general ones, and the features that they have. A drag changes the scene all the time, so only a picture that goes past its first pass is worth compiling for.
    func best(_ f: Features, compile: Bool) -> (Set, Features) {
        lock.withLock {
            if let p = small[f] { return (p, f) }
            if compile && started.insert(f).inserted { Self.queue.async { self.compile(f) } }
            return (general, .all)
        }
    }
    static let queue = DispatchQueue(label: "app.talus.programs", qos: .userInitiated)
    /// If it fails, the general programs stay in use.
    func compile(_ f: Features) {
        let c = MTLFunctionConstantValues()
        for (i, var v) in [f.shapes, f.parts, f.noises, f.mixes, f.slots].enumerated() {
            c.setConstantValue(&v, type: .uint, index: i)
        }
        guard let inlined, let p = try? Self.compile(device, inlined, c, Kernel.allCases.filter { $0.needed(for: f) })
        else { return }
        lock.withLock {
            if small.count == 32 { (small, started) = ([:], [f]) }  // a long session tries many kinds of scenes
            small[f] = p
        }
    }
    private static func compile(
        _ device: MTLDevice, _ library: MTLLibrary, _ values: MTLFunctionConstantValues, _ kernels: [Kernel]
    ) throws -> Set {
        let lock = NSLock()
        var done: Set = [:], failure: Error?
        DispatchQueue.concurrentPerform(iterations: kernels.count) { i in
            let p = Result {
                try device.makeComputePipelineState(
                    function: library.makeFunction(name: kernels[i].rawValue, constantValues: values))
            }
            lock.withLock {
                switch p {
                case .success(let p): done[kernels[i]] = p
                case .failure(let e): failure = e
                }
            }
        }
        if let failure { throw failure }
        return done
    }
}
