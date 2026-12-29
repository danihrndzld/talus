import Foundation

public enum LandForm: String, CaseIterable, Identifiable {
    case mountains = "Mountains", ridges = "Ridges", canyons = "Canyons", mesas = "Mesas", dunes = "Dunes"
    case craters = "Craters", hills = "Rolling Hills", crystals = "Crystals", volcano = "Volcano", islands = "Islands"
    public var id: String { rawValue }
    /// The highest point after the heights are stretched; hills and dunes stay low.
    var top: Float { self == .hills || self == .dunes ? 0.5 : 0.95 }
}
public extension Terrain {
    static func make(_ form: LandForm, n: Int = 256, seed: Int) -> Terrain {
        var t = flat(n)
        let k = 1 / Float(n - 1)
        let shift = SIMD2(hash01(seed, 1, 7) * 900, hash01(seed, 2, 7) * 900)
        t.fill { i, j in Spot(x: Float(i) * k, y: Float(j) * k, seed: seed, shift: shift).height(form) }
        t.normalize(to: form.top)
        return t
    }
}
/// One place on a new terrain: x and y go from 0 to 1, X and Y are the same place in the noise.
private struct Spot {
    let x: Float, y: Float, X: Float, Y: Float, seed: Int
    /// Distance from the middle; 1 at the middle of each side.
    let r: Float
    /// 1 in the middle, 0 at the border, so the land ends before the edge of the terrain.
    let island: Float

    init(x: Float, y: Float, seed: Int, shift: SIMD2<Float>) {
        self.x = x
        self.y = y
        self.seed = seed
        X = x * 4 + shift.x
        Y = y * 4 + shift.y
        let dx = x - 0.5, dy = y - 0.5
        r = sqrt(dx * dx + dy * dy) * 2
        let fall = max(0, 1 - r * r)
        island = fall * fall * (3 - 2 * fall)
    }
    func height(_ form: LandForm) -> Float {
        switch form {
        case .mountains: mountains
        case .ridges: fbm(X * 0.5, Y * 2, seed, 9, ridged: true) * min(1, island * 2.2)
        case .canyons: canyons
        case .mesas: mesas
        case .dunes: dunes
        case .craters: craters
        case .hills: 0.6 * fbm(X * 0.6, Y * 0.6, seed, 4) * min(1, island * 3)
        case .crystals: crystals
        case .volcano: volcano
        case .islands: max(0, fbm(X * 0.7, Y * 0.7, seed, 8) - 0.45) * 1.8 * min(1, island * 3)
        }
    }
    var mountains: Float {
        (0.75 * fbm(X, Y, seed, 9, ridged: true) + 0.35 * fbm(X * 0.6, Y * 0.6, seed + 5)) * island
    }
    var canyons: Float {
        let v = abs(2 * fbm(X * 0.6, Y * 0.6, seed, 6) - 1), s = min(1, v * 6)
        return (0.12 + 0.75 * s * s * (3 - 2 * s) + 0.13 * fbm(X * 4, Y * 4, seed + 3)) * min(1, island * 5)
    }
    var mesas: Float {
        let v = fbm(X * 0.7, Y * 0.7, seed, 6), s = max(0, min(1, (v - 0.5) * 14))
        let layers = floor(s * 5) / 5 * 0.8 + s * 0.2
        return (layers * 0.8 + 0.12 * v) * min(1, island * 5)
    }
    var dunes: Float {
        let w = X * 1.6 + 1.8 * fbm(X * 0.5, Y * 0.5, seed, 3), p = w - floor(w)
        let slope = p < 0.75 ? p / 0.75 : (1 - p) * 4
        return slope * 0.45 * (0.5 + 0.7 * fbm(X * 0.5, Y, seed + 2, 3)) * min(1, island * 4)
    }
    var craters: Float {
        var h = 0.35 + 0.15 * fbm(X, Y, seed)
        for c in 0..<24 {
            let cx = hash01(c, 1, seed), cy = hash01(c, 2, seed)
            let size = 0.03 + 0.13 * hash01(c, 3, seed) * hash01(c, 4, seed)
            let d = sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)) / size
            // a bowl inside, and a rim that fades out over one more radius
            if d < 2 { h += size * 1.8 * (d < 1 ? d * d - 0.75 : 0.25 * exp(-(d - 1) * 4)) }
        }
        return h * min(1, island * 5)
    }
    var crystals: Float {
        var h: Float = 0
        for c in 0..<40 {
            let angle = hash01(c, 1, seed) * 6.28, q = 0.35 * sqrt(hash01(c, 2, seed))
            let dx = abs(x - (0.5 + q * cos(angle))), dy = abs(y - (0.5 + q * sin(angle)))
            let d = max(dx, dy, 0.7 * (dx + dy)) / (0.03 + 0.05 * hash01(c, 3, seed))
            h = max(h, (1 - q) * (0.4 + 0.6 * hash01(c, 4, seed)) * min(1, max(0, (1.25 - d) * 3)))
        }
        return h
    }
    var volcano: Float {
        let q = r + 0.08 * (fbm(X, Y, seed) - 0.5), c = pow(max(0, 1 - q), 1.7)
        return min(c, 0.62 - c * 0.35) * 1.5 + 0.09 * fbm(X * 2, Y * 2, seed, 7, ridged: true) * island
    }
}
