import Foundation
import simd

/// What the shader needs to know about one pass.
struct Pass {
    let view: View, width: Int, height: Int, sample: Int, mode: RenderMode, time: Double, options: RenderOptions
    /// Side in pixels of the blocks that get a single colour.
    let block: Int
}
extension GPUScene {
    /// The order of the rows is the order of `Uniforms` in Talus.metal.
    func uniforms(_ p: Pass) -> [F4] { camera(p) + skyRows() + airRows() + cloudAndNightRows(p.time) }

    private func camera(_ p: Pass) -> [F4] {
        let s = scene.render, v = p.view
        let look = flags(
            p.options.antialias, !p.options.textures, false, s.gamma, s.dither, p.options.shadows)
        return [
            F4(v.pos, 0), F4(v.right, 0), F4(v.up, 0), F4(v.forward, v.scale),
            F4(bits(p.width), bits(p.height), bits(p.sample), bits(v.projection.rawValue)),
            F4(bits(p.mode.rawValue), bits(look), bits(p.options.maxDepth), bits(p.block)),
            F4(bits(itemCount), bits(planes.count), bits(lightCount), 0),
        ]
    }
    private var sun: V3 { scene.sky.linkSun ? scene.camera.quat.act(scene.sky.sunDir) : scene.sky.sunDir }
    /// What shines on the scene: the sun (-2), the moon (-1) and the lights by number. `lamp` in Talus.metal lets the sun fade out just below the horizon, and the moon stands opposite.
    var shining: [Int32] {
        (scene.sky.sunOn && sun.y > -0.03 ? [-2] : []) + (sun.y < 0 ? [-1] : []) + (0..<Int32(lightCount))
    }
    private func skyRows() -> [F4] {
        let sky = scene.sky, v = sky.v
        return [
            F4(sun, sky.sunOn ? 1 : 0), F4(v.sunColor, v.sunDisc), F4(-sun, v.moonPhase),
            F4(v.skyColor, Float(sky.mode)), F4(v.horizonColor, 0), F4(v.haloColor, v.sunGlow),
            F4(v.ambient, v.shadows),
        ]
    }
    private func airRows() -> [F4] {
        let v = scene.sky.v
        return [
            F4(v.fogAmount, v.fogHeight, v.fogBlend, v.fogTurbulence), F4(v.fogColor, 0),
            F4(v.hazeAmount, v.hazeHeight, v.hazeBlend, 0), F4(v.hazeColor, 0), F4(v.colorPerspective, 400),
        ]
    }
    private func cloudAndNightRows(_ time: Double) -> [F4] {
        let sky = scene.sky, v = sky.v, wind = Float(time) * v.windSpeed * 0.05
        return [
            F4(v.cloudCover, v.cloudHeight, max(0.02, v.cloudFrequency), v.cloudAmplitude),
            F4(sky.cumulus ? 1 : 0, sky.stratus ? 1 : 0, v.cloudTurbulence, wind + v.cloudMorph),
            F4(v.cumulusColor, 0), F4(v.stratusColor, 0),
            F4(v.rainbow, v.rainbowRadius, v.stars, v.comets),
            F4(v.ring, v.ringRadius, sky.secondaryRing ? 1 : 0, v.horizonIllusion),
            F4(v.moonSoftness, v.earthshine, v.moonSize, sky.volumetricWorld ? v.volumetric : 0),
            F4(bits(cloud.0), bits(cloud.1), 0, bits(sky.linkClouds ? 1 : 0)),
            F4(worldTop, worldBottom, Float(time), 3),
        ]
    }
}
