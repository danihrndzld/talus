import simd

/// The two records that describe a material: the colours of its texture, then its channels.
enum LegacyMaterial {
    static let textureSize = 1588, size = 976

    static func textureColors(_ r: LegacyRecord) -> [V3] {
        (0..<3).map { k in
            let v = r.int(0x248 + k * 4)
            return V3(Float(v >> 16 & 255), Float(v >> 8 & 255), Float(v & 255)) / 255
        }
    }
    static func read(_ r: LegacyRecord, name: String, colors: [V3]?) -> Material {
        var m = Material(name.isEmpty ? "Imported" : name)
        m.v.diffuseColor = r.floats3(0x138)
        m.v.ambientColor = r.floats3(0x170)
        m.v.specularColor = r.floats3(0x1a8)
        m.v.specularHalo = r.floats3(0x1e0)
        m.v.transparentColor = r.floats3(0x218)
        func share(_ o: Int) -> Float { max(0, min(1, r.float(o))) }
        m.v.diffusion = share(0x250)
        m.v.ambience = share(0x278)
        m.v.specularity = share(0x2a0)
        m.v.transparency = share(0x2c8)
        m.v.reflection = share(0x2f0)
        m.v.bump = max(-2, min(2, r.float(0x318)))
        m.v.metallicity = share(0x340)
        let refraction = r.float(0x380)
        m.v.refraction = (1...3).contains(refraction) ? refraction : 1
        if let colors { approximateTexture(&m, colors, colorsUseIt: r.int(0x134) & 7 != 0) }
        return m
    }
    /// The layers themselves are not understood, so soft noise in the same colours stands in for them.
    private static func approximateTexture(_ m: inout Material, _ colors: [V3], colorsUseIt: Bool) {
        let noise = TexComponent(Noise(.gradient, 5, octaves: 5), colors)
        m.slots[0] = TexSlot(Texture("Approximation", [noise]), mapping: 1)
        if colorsUseIt {
            m.sources[Channel.diffuseColor.rawValue] = 1
            m.sources[Channel.ambientColor.rawValue] = 1
        }
        m.sources[Channel.bump.rawValue] = m.v.bump != 0 ? 1 : 0
    }
}
