import Foundation
import simd

public enum Channel: Int, CaseIterable, Codable, Identifiable {
    case diffusion, ambience, specularity, metallicity, bump, transparency, reflection, refraction, density
    case diffuseColor, ambientColor, specularColor, specularHalo, transparentColor, volumeColor
    public var id: Int { rawValue }
    public var isColor: Bool { rawValue >= 9 }
    public var label: String {
        [
            "Diffusion", "Ambience", "Specularity", "Metallicity", "Bump height", "Transparency", "Reflection",
            "Refraction", "Base density", "Diffuse", "Ambient", "Specular", "Specular halo", "Transparent", "Volume",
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
