import Foundation

/// A repeatable random number from 0 to 1 for a whole-number position.
public func hash01(_ x: Int, _ y: Int, _ s: Int) -> Float {
    var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263 &+ s &* 1_274_126_177)
    h = (h ^ (h >> 13)) &* 1_274_126_177
    h ^= h >> 16
    return Float(h) / Float(UInt32.max)
}
/// Smooth random values from 0 to 1.
func noise2(_ x: Float, _ y: Float, _ s: Int) -> Float {
    let xi = Int(floor(x)), yi = Int(floor(y))
    let fx = x - floor(x), fy = y - floor(y)
    let u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy)
    let a = hash01(xi, yi, s), b = hash01(xi + 1, yi, s)
    let c = hash01(xi, yi + 1, s), d = hash01(xi + 1, yi + 1, s)
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}
/// Layers of `noise2`, each finer and weaker than the one before. `ridged` folds every layer into sharp crests.
func fbm(_ x: Float, _ y: Float, _ s: Int, _ oct: Int = 8, ridged: Bool = false) -> Float {
    var sum: Float = 0, total: Float = 0, strength: Float = 0.5, crest: Float = 1
    var x = x, y = y
    for i in 0..<oct {
        var n = noise2(x, y, s + i * 31)
        if ridged {
            n = 1 - abs(2 * n - 1)
            n *= n
            sum += strength * n * crest
            crest = min(1, n * 1.8)
        } else {
            sum += strength * n
        }
        total += strength
        strength *= 0.5
        (x, y) = (x * 1.62 + y * 1.18, y * 1.62 - x * 1.18)
    }
    return sum / total
}
/// 0 below 0, 1 above 1, and an even S curve in between.
func smoothstep(_ x: Float) -> Float {
    let t = max(0, min(1, x))
    return t * t * (3 - 2 * t)
}
