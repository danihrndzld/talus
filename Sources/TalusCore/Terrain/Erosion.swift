import Foundation

extension Terrain {
    /// Drops pick up soil where water speeds up and leave it where it slows.
    func rained(drops: Int, seed: Int) -> Terrain {
        var t = self, r = SplitMix(UInt64(bitPattern: Int64(seed)))
        let n = self.n, end = Float(n) - 2
        t.h.withUnsafeMutableBufferPointer { h in
            for _ in 0..<drops {
                var drop = Drop(x: .random(in: 1..<end, using: &r), y: .random(in: 1..<end, using: &r))
                for _ in 0..<40 { if !drop.flow(over: h, n) { break } }
            }
        }
        let soft = t.blurred(1)
        for i in t.h.indices { t.h[i] = max(0, min(1, t.h[i] * 0.6 + soft[i] * 0.4)) }
        return t
    }
    /// Slopes steeper than loose rock can hold slide down.
    func slumped(passes: Int) -> Terrain {
        let steepest = 1.4 / Float(n)
        var t = self
        for _ in 0..<passes {
            let s = t
            t.fill { i, j in
                let c = s.at(i, j)
                var d: Float = 0
                for (a, b) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let e = s.at(i + a, j + b) - c
                    if abs(e) > steepest { d += (e - (e > 0 ? steepest : -steepest)) * 0.2 }
                }
                return c + d
            }
        }
        return t
    }
}
/// One place between four samples: k is the first of them, and u and v how far it is from it.
private struct Between {
    let k: Int, u: Float, v: Float, n: Int
    init(_ x: Float, _ y: Float, _ n: Int) {
        let i = Int(x), j = Int(y)
        k = j * n + i
        u = x - Float(i)
        v = y - Float(j)
        self.n = n
    }
    func height(_ h: UnsafeMutableBufferPointer<Float>) -> Float {
        let near = h[k] * (1 - u) * (1 - v) + h[k + 1] * u * (1 - v)
        return near + h[k + n] * (1 - u) * v + h[k + n + 1] * u * v
    }
    func slope(_ h: UnsafeMutableBufferPointer<Float>) -> SIMD2<Float> {
        let a = h[k], b = h[k + 1], c = h[k + n], d = h[k + n + 1]
        return SIMD2((b - a) * (1 - v) + (d - c) * v, (c - a) * (1 - u) + (d - b) * u)
    }
    func add(_ q: Float, to h: UnsafeMutableBufferPointer<Float>) {
        h[k] += q * (1 - u) * (1 - v)
        h[k + 1] += q * u * (1 - v)
        h[k + n] += q * (1 - u) * v
        h[k + n + 1] += q * u * v
    }
}
private struct Drop {
    var x: Float, y: Float, dx: Float = 0, dy: Float = 0, speed: Float = 1, water: Float = 1, soil: Float = 0

    init(x: Float, y: Float) {
        self.x = x
        self.y = y
    }
    /// Moves one sample downhill and changes the ground it left. Returns false when it stops or leaves the terrain.
    mutating func flow(over h: UnsafeMutableBufferPointer<Float>, _ n: Int) -> Bool {
        let from = Between(x, y, n), end = Float(n) - 2
        guard turn(from.slope(h)) else { return false }
        x += dx
        y += dy
        guard x >= 1, y >= 1, x < end, y < end else { return false }
        let climb = Between(x, y, n).height(h) - from.height(h)
        from.add(exchange(climb), to: h)
        speed = sqrt(max(0, speed * speed - climb * 40))
        water *= 0.985
        return true
    }
    /// Turns downhill, keeping a little of the old direction. False on flat ground.
    private mutating func turn(_ slope: SIMD2<Float>) -> Bool {
        dx = dx * 0.1 - slope.x * 0.9
        dy = dy * 0.1 - slope.y * 0.9
        let l = sqrt(dx * dx + dy * dy)
        if l < 1e-7 { return false }
        dx /= l
        dy /= l
        return true
    }
    /// How much soil the drop leaves (positive) or takes (negative).
    private mutating func exchange(_ climb: Float) -> Float {
        let most = max(-climb, 0.0004) * speed * water * 5
        let left =
            if climb > 0 { min(climb, soil) } else if soil > most { (soil - most) * 0.3 } else {
                -min((most - soil) * 0.3, -climb)
            }
        soil -= left
        return left
    }
}
