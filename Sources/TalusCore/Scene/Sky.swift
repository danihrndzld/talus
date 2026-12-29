import Foundation
import simd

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
