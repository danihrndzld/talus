import Foundation

/// Blocks made only of floats can be interpolated as raw memory, so one keyframe type covers every property group.
func blend<T>(_ a: T, _ b: T, _ t: Float) -> T { combine([a, b], [1 - t, t]) }
/// Weighted sum of blocks of floats. Values that are not finite are left out.
func combine<T>(_ blocks: [T], _ weights: [Float]) -> T {
    precondition(_isPOD(T.self) && MemoryLayout<T>.size % 4 == 0)
    var out = blocks[0]
    withUnsafeMutableBytes(of: &out) { bytes in
        let sum = bytes.bindMemory(to: Float.self)
        for i in sum.indices { sum[i] = 0 }
        for (block, weight) in zip(blocks, weights) {
            withUnsafeBytes(of: block) {
                let v = $0.bindMemory(to: Float.self)
                for i in sum.indices where v[i].isFinite { sum[i] += v[i] * weight }
            }
        }
    }
    return out
}
/// The smooth curve between b and c, given the values before and after them.
func catmull(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ t: Float) -> Float {
    b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
}
/// How much each of those four values weighs at t.
func catmullWeights(_ x: Float) -> [Float] {
    let x2 = x * x, x3 = x2 * x
    return [(-x + 2 * x2 - x3) / 2, (2 - 5 * x2 + 3 * x3) / 2, (x + 4 * x2 - 3 * x3) / 2, (x3 - x2) / 2]
}

public let timeCurves: [(String, [Float])] = [
    ("Linear", [0, 0.25, 0.5, 0.75, 1]), ("Ease In", [0, 0.06, 0.25, 0.56, 1]), ("Ease Out", [0, 0.44, 0.75, 0.94, 1]),
    ("Ease Both", [0, 0.1, 0.5, 0.9, 1]), ("Hold", [0, 0, 0, 0, 0]), ("Reverse", [1, 0.75, 0.5, 0.25, 0]),
    ("There and Back", [0, 0.5, 1, 0.5, 0]),
]
/// Reads a curve given as evenly spaced control values, with x from 0 to 1.
public func curveValue(_ c: [Float], _ x: Float) -> Float {
    guard c.count > 1 else { return x }
    let q = max(0, min(1, x)) * Float(c.count - 1), i = min(Int(q), c.count - 2)
    func p(_ k: Int) -> Float { c[max(0, min(c.count - 1, k))] }
    return max(0, min(1, catmull(p(i - 1), p(i), p(i + 1), p(i + 2), q - Float(i))))
}
