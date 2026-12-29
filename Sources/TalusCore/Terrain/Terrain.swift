import Foundation
import simd

/// Heights are 0...1, stored row by row, n × n samples.
public extension Terrain {
    static func flat(_ n: Int) -> Terrain { Terrain(n: n, h: [Float](repeating: 0, count: n * n)) }

    /// Height at a sample; positions outside the terrain read its nearest edge.
    func at(_ i: Int, _ j: Int) -> Float { h[max(0, min(n - 1, j)) * n + max(0, min(n - 1, i))] }

    /// Height at any place, with u and v from 0 to 1.
    func sample(_ u: Float, _ v: Float) -> Float {
        let x = max(0, min(1, u)) * Float(n - 1), y = max(0, min(1, v)) * Float(n - 1)
        let i = Int(x), j = Int(y), a = x - Float(i), b = y - Float(j)
        let near = at(i, j) * (1 - a) + at(i + 1, j) * a
        let far = at(i, j + 1) * (1 - a) + at(i + 1, j + 1) * a
        return near * (1 - b) + far * b
    }
    func resized(_ m: Int) -> Terrain {
        var t = self
        t.n = m
        t.h = [Float](repeating: 0, count: m * m)
        let k = 1 / Float(m - 1)
        t.fill { sample(Float($0) * k, Float($1) * k) }
        return t
    }
    /// Computes every height from its column and row, on all cores.
    mutating func fill(_ height: (Int, Int) -> Float) {
        let n = self.n
        h.withUnsafeMutableBufferPointer { p in
            let out = UncheckedBox(p)
            withoutActuallyEscaping(height) { f in
                let f = UncheckedBox(f)
                DispatchQueue.concurrentPerform(iterations: n) { j in for i in 0..<n { out.v[j * n + i] = f.v(i, j) } }
            }
        }
    }
    /// Stretches the heights so that they reach from 0 to `top`.
    mutating func normalize(to top: Float = 1) {
        let lo = h.min() ?? 0, hi = h.max() ?? 1
        guard hi > lo else { return }
        for i in h.indices { h[i] = (h[i] - lo) / (hi - lo) * top }
    }
    func blurred(_ passes: Int = 1) -> [Float] {
        var t = self
        for _ in 0..<passes {
            let s = t
            t.fill { i, j in
                let sides = s.at(i - 1, j) + s.at(i + 1, j) + s.at(i, j - 1) + s.at(i, j + 1)
                let above = s.at(i, j) * 4 + sides * 2 + s.at(i - 1, j - 1) + s.at(i + 1, j - 1)
                return (above + s.at(i - 1, j + 1) + s.at(i + 1, j + 1)) / 16
            }
        }
        return t.h
    }
    /// Remap heights through a curve given as 0...1 control values.
    mutating func filter(_ curve: [Float], blend: Float) {
        let m = Float(curve.count - 1)
        for i in h.indices {
            let x = max(0, min(1, h[i])) * m, k = min(Int(x), curve.count - 2)
            let y = curve[k] + (curve[k + 1] - curve[k]) * (x - Float(k))
            h[i] += (y - h[i]) * blend
        }
    }
}
struct UncheckedBox<T>: @unchecked Sendable {
    let v: T
    init(_ v: T) { self.v = v }
}
