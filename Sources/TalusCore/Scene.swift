import Foundation
import simd

public typealias V3 = SIMD3<Float>
public let deg = Float.pi / 180

// MARK: transforms
public struct Xform: Codable, Equatable {
    public var pos = V3(0, 0, 0), rot = V3(0, 0, 0), scale = V3(20, 20, 20)
    public init(pos: V3 = V3(0, 0, 0), rot: V3 = V3(0, 0, 0), scale: V3 = V3(20, 20, 20)) {
        self.pos = pos; self.rot = rot; self.scale = scale
    }
    public var quat: simd_quatf {
        simd_quatf(angle: rot.y * deg, axis: V3(0, 1, 0)) * simd_quatf(angle: rot.x * deg, axis: V3(1, 0, 0))
            * simd_quatf(angle: rot.z * deg, axis: V3(0, 0, 1))
    }
    public var matrix: float4x4 {
        var m = float4x4(quat)
        for i in 0..<3 { m[i] *= scale[i] }
        m[3] = SIMD4(pos, 1); return m
    }
    /// Nearest translate/rotate/scale; shear is dropped.
    public init(_ m: float4x4) {
        var c = [V3(m[0].x, m[0].y, m[0].z), V3(m[1].x, m[1].y, m[1].z), V3(m[2].x, m[2].y, m[2].z)]
        var s = V3(length(c[0]), length(c[1]), length(c[2]))
        if dot(cross(c[0], c[1]), c[2]) < 0 { s.x = -s.x }
        for i in 0..<3 { c[i] /= abs(s[i]) < 1e-9 ? 1 : s[i] }
        let x = asin(max(-1, min(1, -c[2].y)))
        let gimbal = abs(c[2].y) > 0.99999
        rot = V3(x, gimbal ? atan2(-c[0].z, c[0].x) : atan2(c[2].x, c[2].z), gimbal ? 0 : atan2(c[0].y, c[1].y)) / deg
        pos = V3(m[3].x, m[3].y, m[3].z); scale = s
    }
}
public extension float4x4 {
    func point(_ p: V3) -> V3 { let r = self * SIMD4(p, 1); return V3(r.x, r.y, r.z) }
    func dir(_ p: V3) -> V3 { let r = self * SIMD4(p, 0); return V3(r.x, r.y, r.z) }
}

// MARK: textures
public enum NoiseType: Int, Codable, CaseIterable, Identifiable {
    case smooth, gradient, linear, blocks, ridged, cells, cellsFar, cellWalls, diamondCells, squareCells, shards, sine,
        triangle, stripes, ramp, eggCrate, checks, bricks, dots, grid, rings, ripples, spiral, hexagons, cracks, waves,
        weave
    public var id: Int { rawValue }
    public var label: String {
        [
            "Smooth", "Gradient", "Linear", "Blocks", "Ridged", "Cells", "Cells Far", "Cell Walls", "Diamond Cells",
            "Square Cells", "Shards", "Sine", "Triangle", "Stripes", "Ramp", "Egg Crate", "Checks", "Bricks", "Dots",
            "Grid", "Rings", "Ripples", "Spiral", "Hexagons", "Cracks", "Waves", "Weave",
        ][rawValue]
    }
}
public let noiseModes = [
    "Standard", "Irregular", "More Irregular", "Multifractal", "Maximum", "With Rotation", "Minimum", "Multiply",
    "Minimum 90°", "Maximum 90°", "Self-phased", "Displaced Max", "Difference",
]
public let filterNames = [
    "None", "Quantize", "Saw", "Sine", "Absolute", "Power", "Gaussian", "Clip", "Altitude − Slope", "Slope", "Altitude",
    "Orientation", "Smooth Clip", "Snow",
]
public let blendNames = [
    "Parallel", "Combine", "Average", "Multiply", "Maximum", "Soft Maximum", "Minimum", "Soft Minimum", "Add",
    "Subtract", "By First", "By Second", "By Slope", "By Steep Slope", "By Altitude", "By Orientation", "Random",
    "Procedural", "Difference",
]
public let colorModes = ["Gradient", "Banded", "Two-tone", "Spectrum", "Perturbed", "Interleaved"]

public struct Noise: Codable, Equatable {
    public var type = NoiseType.smooth, octaves = 3, mode = 0, dims = 3
    public var freq = V3(4, 4, 4), angle = V3(0, 0, 0)
    public init(_ t: NoiseType = .smooth, _ f: Float = 4, octaves: Int = 3, mode: Int = 0) {
        type = t; freq = V3(f, f, f); self.octaves = octaves; self.mode = mode
    }
    var matrix: [SIMD4<Float>] {
        let f = V3(freq.x, dims > 1 ? freq.y : 0, dims > 2 ? freq.z : 0)
        let r = float3x3(Xform(rot: angle).quat).transpose
        return (0..<3).map { (i: Int) -> F4 in
            let k: Float = f[i]; return F4(r[0][i] * k, r[1][i] * k, r[2][i] * k, 0.13)
        }
    }
}
public struct TexComponent: Codable, Equatable {
    public var noise = Noise(), phase = Noise(.smooth, 2, octaves: 2), phaseAmount: Float = 0
    public var filter = 0, a: Float = 1, b: Float = 0, c: Float = 4
    public var colors = [V3(0.15, 0.1, 0.07), V3(0.5, 0.4, 0.3), V3(0.9, 0.85, 0.75)], colorMode = 0
    public var outColor = true, outAlpha = true, outBump = true, bump: Float = 1
    public init() {}
    public init(
        _ n: Noise, _ c: [V3], filter: Int = 0, a: Float = 1, b: Float = 0, c cc: Float = 4, phase: Float = 0,
        colorMode: Int = 0
    ) {
        noise = n; colors = c; self.filter = filter; self.a = a; self.b = b; self.c = cc; phaseAmount = phase;
        self.colorMode = colorMode
    }
}
public struct Texture: Codable, Equatable, Identifiable {
    public var id = UUID(), name = "Texture", components = [TexComponent()], blend1 = 2, blend2 = 2
    public var picture: UUID? = nil, invertAlpha = false
    public init(_ name: String = "Texture", _ c: [TexComponent] = [TexComponent()], blend1: Int = 2, blend2: Int = 2) {
        self.name = name; components = c; self.blend1 = blend1; self.blend2 = blend2
    }
    public static func random(_ r: inout SplitMix) -> Texture {
        let comps = (0..<Int.random(in: 1...3, using: &r)).map { _ -> TexComponent in
            var c = TexComponent(
                Noise(
                    NoiseType.allCases.randomElement(using: &r)!, .random(in: 1...12, using: &r),
                    octaves: .random(in: 1...5, using: &r), mode: .random(in: 0..<13, using: &r)),
                (0..<3).map { _ in
                    V3(.random(in: 0...1, using: &r), .random(in: 0...1, using: &r), .random(in: 0...1, using: &r))
                })
            c.noise.angle = V3(.random(in: 0...180, using: &r), .random(in: 0...180, using: &r), 0)
            if Bool.random(using: &r) {
                c.phase = Noise(.gradient, .random(in: 1...6, using: &r), octaves: 2);
                c.phaseAmount = .random(in: 0.05...0.6, using: &r)
            }
            if Bool.random(using: &r) {
                c.filter = .random(in: 0..<14, using: &r); c.a = .random(in: 0.5...4, using: &r);
                c.b = .random(in: -1...1, using: &r)
            }
            return c
        }
        return Texture("Random", comps, blend1: .random(in: 0..<19, using: &r), blend2: .random(in: 0..<19, using: &r))
    }
}
public struct SplitMix: RandomNumberGenerator {
    var s: UInt64
    public init(_ seed: UInt64) { s = seed }
    public mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9;
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31)
    }
}

// MARK: materials
public enum Channel: Int, CaseIterable, Codable, Identifiable {
    case diffusion, ambience, specularity, metallicity, bump, transparency, reflection, refraction, density
    case diffuseColor, ambientColor, specularColor, specularHalo, transparentColor, volumeColor
    public var id: Int { rawValue }
    public var isColor: Bool { rawValue >= 9 }
    public var label: String {
        [
            "Diffusion", "Ambience", "Specularity", "Metallicity", "Bump Height", "Transparency", "Reflection",
            "Refraction", "Base Density", "Diffuse", "Ambient", "Specular", "Specular Halo", "Transparent", "Volume",
        ][rawValue]
    }
    public var range: ClosedRange<Float> { self == .bump ? -2...2 : self == .refraction ? 1...3 : 0...1 }
}
public let mappingModes = [
    "Object Space", "World Space", "Parametric", "Parametric Scaled", "Spherical", "Cylindrical", "World Top",
    "Object Top", "Object Front", "Reflection Map", "Random",
]
public let surfaceModes = ["Normal", "Blend Transparency", "Fuzzy", "Light"]
public let volumeModes = ["Flat", "Full", "Light Sensitive"]

public struct TexSlot: Codable, Equatable {
    public var texture = Texture(), mapping = 0, xf = Xform(scale: V3(1, 1, 1))
    public var symmetric = false, decal = false, centered = false, alphaScale = false
    public init(_ t: Texture = Texture(), mapping: Int = 0, scale: Float = 1) {
        texture = t; self.mapping = mapping; xf.scale = V3(scale, scale, scale)
    }
}
/// Only floats, so the timeline can interpolate the whole block at once.
public struct MaterialValues: Codable, Equatable {
    public var diffusion: Float = 0.8, ambience: Float = 0.3, specularity: Float = 0, metallicity: Float = 0,
        bump: Float = 0, transparency: Float = 0, reflection: Float = 0, refraction: Float = 1, density: Float = 0.3
    public var edge: Float = 0, fuzzy: Float = 1, quality: Float = 0.3
    public var diffuseColor = V3(0.7, 0.7, 0.7), ambientColor = V3(0.7, 0.7, 0.7), specularColor = V3(1, 1, 1),
        specularHalo = V3(0.35, 0.35, 0.35), transparentColor = V3(1, 1, 1), volumeColor = V3(1, 1, 1)
    public init() {}
    public subscript(_ c: Channel) -> Float {
        get {
            [diffusion, ambience, specularity, metallicity, bump, transparency, reflection, refraction, density][
                c.rawValue]
        }
        set {
            let k: [WritableKeyPath<Self, Float>] = [
                \.diffusion, \.ambience, \.specularity, \.metallicity, \.bump, \.transparency, \.reflection,
                \.refraction, \.density,
            ]
                ;
            self[keyPath: k[c.rawValue]] = newValue
        }
    }
    public subscript(color c: Channel) -> V3 {
        get {
            [diffuseColor, ambientColor, specularColor, specularHalo, transparentColor, volumeColor][c.rawValue - 9]
        }
        set {
            let k: [WritableKeyPath<Self, V3>] = [
                \.diffuseColor, \.ambientColor, \.specularColor, \.specularHalo, \.transparentColor, \.volumeColor,
            ]
                ;
            self[keyPath: k[c.rawValue - 9]] = newValue
        }
    }
}
public struct Material: Codable, Equatable {
    public var name = "Plain", v = MaterialValues(), volume = false, mode = 0
    public var additive = false, distanceBlur = false, receiveShadows = true, castShadows = true, selfShadows = true,
        blendAltitude = false, blendDistance = false
    public var slots: [TexSlot?] = [nil, nil, nil, nil]
    /// Bit 0...3 = texture A...D. A+B blends by altitude, A+B+C blends by the alpha of C.
    public var sources = [Int](repeating: 0, count: 15)
    public init(_ name: String = "Plain", _ f: (inout Material) -> Void = { _ in }) { self.name = name; f(&self) }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        v = try c.decode(MaterialValues.self, forKey: .v)
        volume = try c.decode(Bool.self, forKey: .volume)
        mode = try c.decode(Int.self, forKey: .mode)
        additive = try c.decode(Bool.self, forKey: .additive)
        distanceBlur = try c.decode(Bool.self, forKey: .distanceBlur)
        receiveShadows = try c.decode(Bool.self, forKey: .receiveShadows)
        castShadows = try c.decode(Bool.self, forKey: .castShadows)
        selfShadows = try c.decode(Bool.self, forKey: .selfShadows)
        blendAltitude = try c.decode(Bool.self, forKey: .blendAltitude)
        blendDistance = try c.decode(Bool.self, forKey: .blendDistance)
        slots = try c.decode([TexSlot?].self, forKey: .slots)
        sources = try c.decode([Int].self, forKey: .sources)
        guard slots.count == 4, sources.count == Channel.allCases.count else {
            throw DecodingError.dataCorruptedError(
                forKey: .slots, in: c, debugDescription: "Material does not have its four textures and 15 channels")
        }
    }
    public mutating func use(_ slot: Int, _ t: Texture, scale: Float = 1, mapping: Int = 0, _ ch: [Channel]) {
        slots[slot] = TexSlot(t, mapping: mapping, scale: scale); for c in ch { sources[c.rawValue] |= 1 << slot }
    }
}

// MARK: objects
public enum Kind: String, Codable, CaseIterable, Identifiable {
    case sphere, torus, cylinder, cube, pyramid, cone, disc, square, terrain, mesh, plane, slab, light, group, path
    public var id: String { rawValue }
    var gpu: UInt32? {
        switch self {
        case .sphere: 0;
        case .torus: 1;
        case .cylinder: 2;
        case .cube: 3;
        case .pyramid: 4;
        case .cone: 5;
        case .disc: 6;
        case .square: 7;
        case .terrain: 8;
        case .mesh: 9;
        case .plane: 10;
        case .slab: 11;
        default: nil
        }
    }
    public var symbol: String {
        switch self {
        case .sphere: "circle.fill";
        case .torus: "circle.circle";
        case .cylinder: "cylinder.fill";
        case .cube: "cube.fill";
        case .pyramid: "pyramid.fill";
        case .cone: "cone.fill";
        case .disc: "circle";
        case .square: "square";
        case .terrain: "mountain.2.fill";
        case .mesh: "diamond.fill";
        case .plane: "water.waves";
        case .slab: "square.stack.3d.down.right";
        case .light: "lightbulb.fill";
        case .group: "folder";
        case .path: "point.topleft.down.to.point.bottomright.curvepath"
        }
    }
}
public enum BooleanOp: Int, Codable, CaseIterable, Identifiable {
    case neutral, positive, negative, intersect; public var id: Int { rawValue };
    public var label: String { "\(self)".capitalized }
}
public enum LightKind: Int, Codable, CaseIterable, Identifiable {
    case radial, spot, squareSpot, squareParallel, roundParallel; public var id: Int { rawValue };
    public var label: String { ["Radial", "Spotlight", "Square Spotlight", "Parallel", "Round Parallel"][rawValue] }
}
public struct LightValues: Codable, Equatable {
    public var color = V3(1, 0.95, 0.85), intensity: Float = 1.2, range: Float = 40, softness: Float = 0.2,
        visible: Float = 0
    ; public init() {}
}
public struct Light: Codable, Equatable {
    public var kind = LightKind.radial, v = LightValues(), falloff = 2, castShadows = true, volumeShadows = false,
        gel: Texture? = nil
    public init(_ k: LightKind = .radial) { kind = k }
}
public struct Terrain: Codable, Equatable {
    public var n: Int, h: [Float], clipLow: Float = 0, clipHigh: Float = 1, solid = true, lattice = false, smooth = true
    public init(n: Int, h: [Float]) { self.n = n; self.h = h }
    enum CodingKeys: CodingKey { case n, data, clipLow, clipHigh, solid, lattice, smooth }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); n = try c.decode(Int.self, forKey: .n)
        guard (2...8192).contains(n) else {
            throw DecodingError.dataCorruptedError(forKey: .n, in: c, debugDescription: "Terrain size is out of range")
        }
        let raw = try inflate(c.decode(Data.self, forKey: .data), limit: n * n * 2, d.userInfo[Budget.key] as? Budget)
        guard raw.count == n * n * 2 else {
            throw DecodingError.dataCorruptedError(
                forKey: .data, in: c, debugDescription: "Height data does not match its size")
        }
        h = raw.withUnsafeBytes { b in
            (0..<raw.count / 2).map {
                Float(UInt16(littleEndian: b.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self))) / 65535
            }
        }
        clipLow = try c.decode(Float.self, forKey: .clipLow); clipHigh = try c.decode(Float.self, forKey: .clipHigh);
        solid = try c.decode(Bool.self, forKey: .solid); lattice = try c.decode(Bool.self, forKey: .lattice);
        smooth = try c.decode(Bool.self, forKey: .smooth)
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self); try c.encode(n, forKey: .n)
        let raw = h.map { UInt16((max(0, min(1, $0)) * 65535).rounded()).littleEndian }.withUnsafeBytes { Data($0) }
        try c.encode((raw as NSData).compressed(using: .lzfse) as Data, forKey: .data)
        try c.encode(clipLow, forKey: .clipLow); try c.encode(clipHigh, forKey: .clipHigh);
        try c.encode(solid, forKey: .solid); try c.encode(lattice, forKey: .lattice);
        try c.encode(smooth, forKey: .smooth)
    }
}
public struct Object: Codable, Equatable, Identifiable {
    public var id = UUID(), name: String, kind: Kind, xf = Xform(), parent: UUID? = nil, material = Material()
    public var boolean = BooleanOp.neutral, transferMaterial = false, hidden = false, locked = false, showBox = false,
        family = 0
    public var torusRadius: Float = 0.25, terrain: Terrain? = nil, mesh: UUID? = nil, light: Light? = nil
    public var points: [V3] = [], closed = false  // path
    public var target: UUID? = nil  // tracking
    public var followPath: UUID? = nil, pathPosition: Float = 0, alignToPath = false
    public var inheritMove = true, inheritRotate = true, inheritScale = true
    public var loop = LoopMode.once, url = ""  // url: used by the HTML image map
    public init(_ kind: Kind, _ name: String? = nil, _ xf: Xform = Xform()) {
        self.kind = kind; self.name = name ?? kind.rawValue.capitalized; self.xf = xf
    }
}
public enum LoopMode: Int, Codable, CaseIterable, Identifiable {
    case once, `repeat`, pendulum, circular; public var id: Int { rawValue };
    public var label: String { ["One Shot", "Repeat", "Pendulum", "Circular"][rawValue] }
}
public let familyColors: [V3] = [
    V3(0.62, 0.66, 0.7), V3(0.95, 0.45, 0.35), V3(0.98, 0.7, 0.25), V3(0.85, 0.85, 0.3), V3(0.45, 0.8, 0.4),
    V3(0.3, 0.75, 0.75), V3(0.35, 0.55, 0.95), V3(0.7, 0.45, 0.9), V3(0.95, 0.5, 0.75),
]

public struct CameraValues: Codable, Equatable {
    public var pos = V3(0, 14, -90), yaw: Float = 0, pitch: Float = -4, bank: Float = 0, fov: Float = 50,
        panX: Float = 0, panY: Float = 0, zoom: Float = 1
    ; public init() {}
}
public struct Camera: Codable, Equatable {
    public var v = CameraValues(), target: UUID? = nil, parent: UUID? = nil, followPath: UUID? = nil,
        pathPosition: Float = 0, travel = false
    ; public init() {}
    public var quat: simd_quatf {
        simd_quatf(angle: v.yaw * deg, axis: V3(0, 1, 0)) * simd_quatf(angle: -v.pitch * deg, axis: V3(1, 0, 0))
            * simd_quatf(angle: v.bank * deg, axis: V3(0, 0, 1))
    }
    public mutating func look(at p: V3) {
        let d = p - v.pos; guard length(d) > 1e-4 else { return }; v.yaw = atan2(d.x, d.z) / deg;
        v.pitch = atan2(d.y, length(SIMD2(d.x, d.z))) / deg
    }
}
public let skyModes = ["Soft Sky", "Darker Sky", "Custom Sky", "Atmosphere Off"]
public struct SkyValues: Codable, Equatable {
    public var azimuth: Float = 60, altitude: Float = 32, sunColor = V3(1.05, 1, 0.92), sunGlow: Float = 0.6,
        sunDisc: Float = 1
    public var skyColor = V3(0.16, 0.34, 0.72), horizonColor = V3(0.66, 0.78, 0.92), haloColor = V3(1, 0.85, 0.6),
        ambient = V3(0.6, 0.65, 0.75), shadows: Float = 0.9
    public var fogAmount: Float = 0, fogHeight: Float = 8, fogBlend: Float = 0.2, fogTurbulence: Float = 0,
        fogColor = V3(0.85, 0.88, 0.92)
    public var hazeAmount: Float = 0.25, hazeHeight: Float = 10, hazeBlend: Float = 0.6,
        hazeColor = V3(0.75, 0.82, 0.92), colorPerspective = V3(0.7, 1, 1.5)
    public var cloudCover: Float = 0.45, cloudHeight: Float = 320, cloudFrequency: Float = 1,
        cloudAmplitude: Float = 0.4, cloudTurbulence: Float = 0.5, cumulusColor = V3(1, 1, 1),
        stratusColor = V3(1, 1, 1), windSpeed: Float = 0, windAngle: Float = 0, cloudMorph: Float = 0
    public var rainbow: Float = 0, rainbowRadius: Float = 0.73, stars: Float = 0.8, comets: Float = 0, ring: Float = 0,
        ringRadius: Float = 0.25, horizonIllusion: Float = 0
    public var moonPhase: Float = 0.5, moonSoftness: Float = 0.1, earthshine: Float = 0.3, moonSize: Float = 1,
        volumetric: Float = 0.3
    public init() {}
}
public struct Sky: Codable, Equatable {
    public var name = "Default", v = SkyValues(), mode = 0, cumulus = true, stratus = true, sunOn = true,
        linkClouds = false, linkSun = false, secondaryRing = false, volumetricWorld = false
    public var cumulusTexture: Texture? = nil, stratusTexture: Texture? = nil
    public init(_ name: String = "Default", _ f: (inout Sky) -> Void = { _ in }) { self.name = name; f(&self) }
    public var sunDir: V3 {
        V3(
            sin(v.azimuth * deg) * cos(v.altitude * deg), sin(v.altitude * deg),
            cos(v.azimuth * deg) * cos(v.altitude * deg))
    }
}
public struct Picture: Codable, Equatable, Identifiable {
    public var id = UUID(), name: String, png: Data;
    public init(name: String, png: Data) { self.name = name; self.png = png }
}
public struct RenderSettings: Codable, Equatable {
    public var width = 960, height = 540, samples = 16, maxDepth = 6, gamma = true, dither = true, textures = true,
        shadows = true
    ; public init() {}
}

public struct Scene: Codable, Equatable {
    public var objects: [Object] = [], meshes: [UUID: Mesh] = [:], pictures: [Picture] = [], camera = Camera(),
        sky = Sky(), render = RenderSettings(), timeline = Timeline()
    public var savedCameras: [CameraValues?] = [nil, nil, nil, nil],
        families = ["None", "Terrain", "Water", "Plants", "Buildings", "Rocks", "Lights", "Vehicles", "Other"]
    public init() {}
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        objects = try c.decode([Object].self, forKey: .objects);
        meshes = try c.decode([UUID: Mesh].self, forKey: .meshes);
        pictures = try c.decode([Picture].self, forKey: .pictures); camera = try c.decode(Camera.self, forKey: .camera);
        sky = try c.decode(Sky.self, forKey: .sky); render = try c.decode(RenderSettings.self, forKey: .render);
        timeline = try c.decode(Timeline.self, forKey: .timeline)
        let views = try c.decode([CameraValues?].self, forKey: .savedCameras)
        savedCameras = (0..<4).map { $0 < views.count ? views[$0] : nil };
        families = try c.decode([String].self, forKey: .families); untangle(); limitSettings()
    }
    private mutating func limitSettings() {
        timeline.duration = max(0.1, min(3600, timeline.duration))
        timeline.fps = max(1, min(240, timeline.fps))
        render.width = max(1, min(16384, render.width))
        render.height = max(1, min(16384, render.height))
        render.samples = max(1, min(65536, render.samples))
    }
    /// Damaged files can hold parent loops, repeated IDs, missing parents or endless nesting. Any of them could make `bounds` recurse forever, some only after a merge.
    mutating func untangle() {
        var up: [UUID: UUID] = [:], known = Set<UUID>()
        for i in objects.indices where !known.insert(objects[i].id).inserted { objects[i].id = UUID() }
        for i in objects.indices {
            if let p = objects[i].parent, !known.contains(p) { objects[i].parent = nil };
            up[objects[i].id] = objects[i].parent
        }
        for i in objects.indices {
            var seen = Set([objects[i].id]), p = objects[i].parent;
            while let q = p {
                if seen.count > 128 || !seen.insert(q).inserted {
                    objects[i].parent = nil; up[objects[i].id] = nil; break
                }; p = up[q]
            }
        }
    }
    public static func starter() -> Scene {
        var s = Scene(); var g = Object(.plane, "Ground"); g.material = Presets.materials[0].items[0];
        g.xf.scale = V3(1, 1, 1); s.objects = [g]; s.timeline.duration = 6; return s
    }

    public func index(_ id: UUID?) -> Int? { id.flatMap { i in objects.firstIndex { $0.id == i } } }
    public subscript(id: UUID) -> Object? {
        get { index(id).map { objects[$0] } }
        set { if let i = index(id), let v = newValue { objects[i] = v } }
    }
    public func children(_ id: UUID) -> [Object] { objects.filter { $0.parent == id } }
    public func descendants(_ id: UUID) -> Set<UUID> {
        var out = Set([id]), grew = true;
        while grew {
            let n = out.count; for o in objects { if let p = o.parent, out.contains(p) { out.insert(o.id) } };
            grew = out.count > n
        }; return out
    }
    /// World matrices for every object. Parent cycles in damaged files resolve to identity instead of recursing.
    public func worlds() -> [UUID: float4x4] {
        var out: [UUID: float4x4] = [:];
        let byID = Dictionary(objects.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func w(_ o: Object, _ depth: Int) -> float4x4 {
            if let m = out[o.id] { return m }
            var m = o.xf.matrix
            if let p = o.parent.flatMap({ byID[$0] }), depth < 64 {
                var pm = w(p, depth + 1)
                if !(o.inheritMove && o.inheritRotate && o.inheritScale) {
                    var x = Xform(pm); if !o.inheritMove { x.pos = .zero }; if !o.inheritRotate { x.rot = .zero };
                    if !o.inheritScale { x.scale = V3(1, 1, 1) }; pm = x.matrix
                }
                m = pm * m
            }
            out[o.id] = m; return m
        }
        for o in objects { _ = w(o, 0) }
        return out
    }
    public func bounds(_ o: Object, _ worlds: [UUID: float4x4]) -> (V3, V3) {
        guard let m = worlds[o.id] else { return (.zero, .zero) }
        if o.kind == .group {
            let b = objects.filter { $0.parent == o.id && $0.kind != .plane }.map { bounds($0, worlds) };
            if let f = b.first { return b.dropFirst().reduce(f) { (simd_min($0.0, $1.0), simd_max($0.1, $1.1)) } };
            return (m.point(.zero), m.point(.zero))
        }
        if o.kind == .path {
            let p = o.points.map { m.point($0) };
            return (p.reduce(V3(repeating: .infinity), simd_min), p.reduce(V3(repeating: -.infinity), simd_max))
        }
        var e = V3(0.5, 0.5, 0.5); if o.kind == .disc || o.kind == .square { e.y = 0 };
        if o.kind == .torus { e.y = o.torusRadius / 2 }; if o.kind == .plane { e = .zero }
        let r = abs(m.dir(V3(e.x, 0, 0))) + abs(m.dir(V3(0, e.y, 0))) + abs(m.dir(V3(0, 0, e.z))), c = m.point(.zero);
        return (c - r, c + r)
    }
    /// Keep an object where it is on screen while its parent changes.
    public mutating func reparent(_ id: UUID, to p: UUID?) {
        guard let i = index(id), p != id, p.map({ !descendants(id).contains($0) }) ?? true else { return }
        let w = worlds(), pm = p.flatMap { w[$0] } ?? matrix_identity_float4x4
        objects[i].xf = Xform(pm.inverse * w[id]!); objects[i].parent = p
    }
    @discardableResult public mutating func group(_ ids: Set<UUID>) -> UUID? {
        let tops = objects.filter { o in ids.contains(o.id) && !(o.parent.map(ids.contains) ?? false) };
        guard !tops.isEmpty else { return nil }
        let w = worlds(); let b = tops.map { bounds($0, w) };
        let c =
            (b.map(\.0).reduce(V3(repeating: .infinity), simd_min)
                + b.map(\.1).reduce(V3(repeating: -.infinity), simd_max)) / 2
        let g = Object(
            .group, "Group \(objects.filter { $0.kind == .group }.count + 1)", Xform(pos: c, scale: V3(1, 1, 1)));
        objects.append(g); for t in tops { reparent(t.id, to: g.id) }; return g.id
    }
    public mutating func ungroup(_ id: UUID) {
        guard self[id]?.kind == .group else { return }; let p = self[id]?.parent;
        for c in children(id) { reparent(c.id, to: p) }; objects.removeAll { $0.id == id }
    }
    public mutating func delete(_ ids: Set<UUID>) {
        var gone = ids; for i in ids where self[i]?.kind == .group { gone.formUnion(descendants(i)) }
        for o in objects where !gone.contains(o.id) && (o.parent.map(gone.contains) ?? false) {
            reparent(o.id, to: nil)
        }
        objects.removeAll { gone.contains($0.id) }; timeline.tracks.removeAll { $0.object.map(gone.contains) ?? false }
        for i in objects.indices {
            if objects[i].target.map(gone.contains) ?? false { objects[i].target = nil };
            if objects[i].followPath.map(gone.contains) ?? false { objects[i].followPath = nil }
        }
        if camera.target.map(gone.contains) ?? false { camera.target = nil };
        if camera.parent.map(gone.contains) ?? false { camera.parent = nil };
        if camera.followPath.map(gone.contains) ?? false { camera.followPath = nil }
        let used = Set(objects.compactMap(\.mesh)); meshes = meshes.filter { used.contains($0.key) }
    }
    /// Copies objects with their children, offset by one step; used by Duplicate, Replicate and Paste.
    @discardableResult public mutating func copy(
        _ src: [Object], step: Xform = Xform(scale: V3(1, 1, 1)), times: Int = 1
    ) -> Set<UUID> {
        var last = Set<UUID>()
        for k in 1...max(1, times) {
            let map = Dictionary(uniqueKeysWithValues: src.map { ($0.id, UUID()) }); last = []
            for o in src {
                var n = o; n.id = map[o.id]!;
                if let p = o.parent, let q = map[p] {
                    n.parent = q
                } else {
                    n.xf.pos += step.pos * Float(k); n.xf.rot += step.rot * Float(k);
                    n.xf.scale *= pow(step.scale, V3(repeating: Float(k))); last.insert(n.id);
                    if n.parent.map({ index($0) == nil }) ?? false { n.parent = nil }
                }; n.target = n.target.map { map[$0] ?? $0 }; n.followPath = n.followPath.map { map[$0] ?? $0 };
                objects.append(n)
            }
        }
        return last
    }
    public mutating func merge(_ o: Scene) {
        objects += o.objects.filter { index($0.id) == nil }; meshes.merge(o.meshes) { a, _ in a };
        let have = Set(pictures.map(\.id)); pictures += o.pictures.filter { !have.contains($0.id) };
        timeline.tracks += o.timeline.tracks.filter { t in
            t.object != nil && !timeline.tracks.contains { $0.id == t.id }
        }
    }
    public static func load(_ d: Data) throws -> Scene { try decoder().decode(Scene.self, from: d) }
    /// A decoder for one file that Talus did not necessarily write.
    public static func decoder() -> JSONDecoder { let d = JSONDecoder(); d.userInfo[Budget.key] = Budget(); return d }
    public func data() throws -> Data { try JSONEncoder().encode(self) }
}
func pow(_ a: V3, _ b: V3) -> V3 { V3(Foundation.pow(a.x, b.x), Foundation.pow(a.y, b.y), Foundation.pow(a.z, b.z)) }
