import Foundation

public enum TerrainTool: String, CaseIterable, Identifiable {
    case invert = "Invert", flatten = "Clear", fractal = "Fractal", eroded = "Eroded Fractal"
    case raise = "Raise", lower = "Lower", contrast = "Contrast", sharpen = "Sharpen", smooth = "Smooth"
    case gaussianEdges = "Gaussian Edges", squareEdges = "Square Edges", roundEdges = "Round Edges"
    case basicNoise = "Basic Noise", slopeNoise = "Slope Noise", heightNoise = "Height Noise"
    case erode = "Erode", thermal = "Slump"
    case spikes = "Spikes", mounds = "Mounds", dampen = "Dampen", equalize = "Equalize", posterize = "Posterize"
    case mosaic = "Mosaic", sawtooth = "Sawtooth", contours = "Subcontours"
    case blobs = "Blob Maker", reliefNoise = "Relief Noise", raiseEdges = "Raise Edges", plateaus = "Subplateaus"
    case ridges = "Cross Ridges", ridges2 = "Cross Ridges 2", bubbles = "Bubble Ridges"
    public var id: String { rawValue }
    public static let sections: [(String, [TerrainTool])] = [
        ("Generate", [.fractal, .eroded, .flatten, .invert]),
        (
            "Shape",
            [
                .raise, .lower, .contrast, .sharpen, .smooth, .gaussianEdges, .squareEdges, .roundEdges, .basicNoise,
                .slopeNoise, .heightNoise, .erode, .thermal,
            ]
        ),
        ("Filter", [.spikes, .mounds, .dampen, .equalize, .posterize, .mosaic, .sawtooth, .contours]),
        ("Geometry", [.blobs, .reliefNoise, .raiseEdges, .plateaus, .ridges, .ridges2, .bubbles]),
    ]
    /// These replace the canvas; the others mix into it.
    var replacesCanvas: Bool { [.invert, .flatten, .fractal, .eroded].contains(self) }
}
public extension Terrain {
    /// Apply a tool; `amount` 0...1 mixes the result in, `mask` limits it to a painted selection.
    mutating func apply(_ tool: TerrainTool, amount: Float = 0.5, seed: Int = 1, mask: [Float]? = nil) {
        let new = result(of: tool, seed: seed).h, mix = tool.replacesCanvas ? 1 : amount * 2
        for i in h.indices { h[i] = max(0, min(1, h[i] + (new[i] - h[i]) * mix * (mask?[i] ?? 1))) }
    }
}
extension Terrain {
    /// One line per tool. The compiler checks that none is missing, so this long switch stays whole.
    fileprivate func result(of tool: TerrainTool, seed: Int) -> Terrain {
        switch tool {
        case .invert: changed { 1 - $0 }
        case .flatten: .flat(n)
        case .fractal: .make(.mountains, n: n, seed: seed)
        case .eroded: .erodedMountains(n: n, drops: n * n / 3, seed: seed)
        case .raise: changed { $0 + 0.2 }
        case .lower: changed { $0 - 0.2 }
        case .contrast: changed { ($0 - 0.5) * 1.6 + 0.5 }
        case .sharpen: comparedToBlur(2) { $0 * 2.5 - $1 * 1.5 }
        case .smooth: smoothed(max(2, scaled(6)))
        case .gaussianEdges: filled { at($0, $1) * smoothstep(edge($0, $1).round * 1.6) }
        case .squareEdges: filled { at($0, $1) * smoothstep(edge($0, $1).square * 6) }
        case .roundEdges: filled { at($0, $1) * smoothstep(edge($0, $1).round * 7) }
        case .basicNoise: filled { at($0, $1) + (hash01($0, $1, seed) - 0.5) * 0.12 }
        case .slopeNoise: filled { at($0, $1) + (hash01($0, $1, seed) - 0.5) * 0.25 * slope($0, $1) }
        case .heightNoise: filled { at($0, $1) + (hash01($0, $1, seed) - 0.5) * 0.25 * at($0, $1) }
        case .erode: rained(drops: n * n / 4, seed: seed)
        case .thermal: slumped(passes: 24)
        case .spikes: spikes(seed)
        case .mounds: comparedToBlur(max(3, scaled(8))) { max($1, $0 * 0.85) }
        case .dampen: dampened
        case .equalize: equalized
        case .posterize: changed { ($0 * 8).rounded(.down) / 8 }
        case .mosaic: mosaic(max(2, scaled(12)))
        case .sawtooth: changed { $0 * 3 - floor($0 * 3) }
        case .contours: changed { $0 + 0.025 * sin($0 * 2 * .pi * 14) }
        case .blobs: blobs(seed)
        case .reliefNoise: filled { at($0, $1) + 0.3 * (fbm(along($0) * 14, along($1) * 14, seed, 5) - 0.5) }
        case .raiseEdges: filled { max(at($0, $1), 1 - smoothstep(edge($0, $1).square * 8)) }
        case .plateaus: changed(plateau)
        case .ridges: ridges
        case .ridges2: filled { at($0, $1) + 0.1 * crest(along($0), 14) * crest(along($1), 14) }
        case .bubbles: changed { $0 + 0.07 * abs(sin($0 * .pi * 9)) }
        }
    }

    // MARK: ways to build a result
    private func filled(_ height: (Int, Int) -> Float) -> Terrain {
        var t = self
        t.fill(height)
        return t
    }
    private func changed(_ height: (Float) -> Float) -> Terrain { filled { height(at($0, $1)) } }
    private func comparedToBlur(_ passes: Int, _ height: (Float, Float) -> Float) -> Terrain {
        let soft = blurred(passes)
        return filled { height(at($0, $1), soft[$1 * n + $0]) }
    }

    // MARK: measures
    /// A size chosen for 256 samples, for a terrain of this size.
    private func scaled(_ size: Int) -> Int { Int(Float(size) * (Float(n) / 256)) }
    /// Position of a column or row, from 0 to 1.
    private func along(_ i: Int) -> Float { Float(i) / Float(n - 1) }
    /// Distance to the border, 0 at the border and 1 in the middle, for a square and for a round border.
    private func edge(_ i: Int, _ j: Int) -> (square: Float, round: Float) {
        let x = abs(along(i) * 2 - 1), y = abs(along(j) * 2 - 1)
        return (1 - max(x, y), 1 - min(1, sqrt(x * x + y * y)))
    }
    private func slope(_ i: Int, _ j: Int) -> Float {
        let a = at(i + 1, j) - at(i - 1, j), b = at(i, j + 1) - at(i, j - 1)
        return min(1, sqrt(a * a + b * b) * Float(n - 1) / 16)
    }
    /// 1 on evenly spaced sharp crests, 0 between them.
    private func crest(_ x: Float, _ count: Float) -> Float { 1 - abs(sin(x * .pi * count)) }

    // MARK: tools that need more than one line
    static func erodedMountains(n: Int = 256, drops: Int, seed: Int) -> Terrain {
        var t = Terrain.make(.mountains, n: n, seed: seed).rained(drops: drops, seed: seed)
        t.normalize(to: 0.95)
        return t
    }
    private func smoothed(_ passes: Int) -> Terrain {
        var t = self
        t.h = blurred(passes)
        return t
    }
    private func spikes(_ seed: Int) -> Terrain {
        filled { i, j in
            let v = at(i, j)
            return v + (hash01(i / 3, j / 3, seed) > 0.9 ? 0.35 * v : 0)
        }
    }
    private var dampened: Terrain {
        let mean = h.reduce(0, +) / Float(h.count)
        return changed { mean + ($0 - mean) * 0.4 }
    }
    /// Spreads the heights so that every height covers the same area.
    private var equalized: Terrain {
        func level(_ v: Float) -> Int { max(0, min(1023, Int(v * 1023))) }
        var count = [Int](repeating: 0, count: 1024), below = 0
        for v in h { count[level(v)] += 1 }
        let share = count.map { c -> Float in
            below += c
            return Float(below) / Float(n * n)
        }
        return changed { share[level($0)] }
    }
    private func mosaic(_ size: Int) -> Terrain {
        filled { at($0 / size * size + size / 2, $1 / size * size + size / 2) }
    }
    private func blobs(_ seed: Int) -> Terrain {
        filled { i, j in
            let x = along(i) * 7, y = along(j) * 7
            var m: Float = 0
            for cy in Int(y) - 1...Int(y) + 1 {
                for cx in Int(x) - 1...Int(x) + 1 {
                    let ex = Float(cx) + hash01(cx, cy, seed) - x, ey = Float(cy) + hash01(cx, cy, seed + 1) - y
                    m = max(m, 1 - (ex * ex + ey * ey) * 1.6)
                }
            }
            return max(at(i, j), sqrt(max(0, m)) * 0.7)
        }
    }
    private func plateau(_ height: Float) -> Float {
        let v = height * 6, f = v - floor(v)
        return (floor(v) + smoothstep((f - 0.55) * 3)) / 6
    }
    private var ridges: Terrain {
        filled { i, j in at(i, j) + 0.12 * crest(Float(i + j) / Float(n - 1), 12) * (0.4 + at(i, j)) }
    }
}
