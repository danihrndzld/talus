import Foundation
import simd

extension Material {
    /// Stops all light, whatever its textures say. The shadow search can end at such an object.
    var blocksLight: Bool {
        let fed = slots.indices.contains { slots[$0] != nil && sources[Channel.transparency.rawValue] >> $0 & 1 == 1 }
        return castShadows && selfShadows && !volume && mode == 0 && v.transparency <= 0 && !fed
    }
}
extension GPUScene {
    /// Adds a texture and returns its number.
    func addTexture(_ t: Texture) -> Int32 {
        let i = Int32(tex.count / Self.textureRows), picture = t.picture.flatMap { pictureIndex[$0] }
        let parts = Array(t.components.prefix(3))
        tex.append(F4(bits(max(1, parts.count)), bits(t.blend1), bits(t.blend2), bits(picture != nil ? 1 : 0)))
        tex.append(F4(Float(picture ?? 0), t.invertAlpha ? 1 : 0, 0, 0))
        for k in 0..<3 { addComponent(k < parts.count ? parts[k] : TexComponent()) }
        return i
    }
    private func addComponent(_ c: TexComponent) {
        addNoise(c.noise, octaves: 10, 0)
        addNoise(c.phase, octaves: 8, c.phaseAmount)
        tex.append(F4(bits(c.filter), c.a, c.b, c.c))
        for color in (c.colors + [V3](repeating: .zero, count: 3)).prefix(3) { tex.append(F4(color, 0)) }
        tex.append(F4(bits(c.colorMode), bits(flags(c.outColor, c.outAlpha, c.outBump)), c.bump, 0))
    }
    private func addNoise(_ n: Noise, octaves most: Int, _ amount: Float) {
        tex.append(F4(bits(n.type.rawValue), bits(max(1, min(most, n.octaves))), bits(n.mode), amount))
        tex += n.matrix
    }
    /// Adds a material with its textures and returns its number.
    func addMaterial(_ m: Material) -> UInt32 {
        let i = UInt32(mat.count / Self.materialRows), v = m.v
        let textures = m.slots.map { $0.map { addTexture($0.texture) } ?? -1 }
        /// The slots that feed a channel and hold a texture.
        let used = flags(m.slots[0] != nil, m.slots[1] != nil, m.slots[2] != nil, m.slots[3] != nil)
        func source(_ c: Channel) -> UInt32 { UInt32(truncatingIfNeeded: m.sources[c.rawValue]) & used }
        mat.append(F4(v.diffusion, v.ambience, v.specularity, v.metallicity))
        mat.append(F4(v.bump, v.transparency, v.reflection, v.refraction))
        mat.append(F4(v.density, v.edge, v.fuzzy, v.quality))
        for c in Channel.allCases where c.isColor { mat.append(F4(v[color: c], Float(source(c)))) }
        mat.append(u4(source(.diffusion), source(.ambience), source(.specularity), source(.metallicity)))
        mat.append(u4(source(.bump), source(.transparency), source(.reflection), source(.refraction)))
        mat.append(u4(source(.density)))
        let switches = flags(
            m.additive, m.distanceBlur, m.receiveShadows, m.castShadows, m.selfShadows, m.blendAltitude,
            m.blendDistance)
        mat.append(F4(bits(m.mode), bits(switches), bits(m.volume ? 1 : 0), 0))
        mat.append(F4(bits(textures[0]), bits(textures[1]), bits(textures[2]), bits(textures[3])))
        for s in m.slots { mat.append(s.map(mapping) ?? .zero) }
        for s in m.slots { mat += placement(s?.xf ?? Xform(scale: V3(1, 1, 1))) }
        return i
    }
    private func mapping(_ s: TexSlot) -> F4 {
        F4(bits(s.mapping), bits(flags(s.symmetric, s.decal, s.centered, s.alphaScale)), 0, 0)
    }
    /// From object space to texture space: move, turn back, and divide by the size.
    private func placement(_ x: Xform) -> [F4] {
        let size = x.scale.replacing(with: 1e-3, where: abs(x.scale) .< 1e-3)
        var move = matrix_identity_float4x4
        move[3] = F4(-x.pos, 1)
        return rows(float4x4(diagonal: F4(1 / size, 1)) * float4x4(x.quat).transpose * move)
    }
}
