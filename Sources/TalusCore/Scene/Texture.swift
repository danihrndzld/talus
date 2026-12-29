import Foundation
import simd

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
