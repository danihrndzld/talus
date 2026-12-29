import Foundation
import simd

/// Height-map operations. Heights are 0...1, stored row by row, n × n samples.
public enum TerrainTool: String, CaseIterable, Identifiable {
    case invert = "Invert", flatten = "Clear", fractal = "Fractal", eroded = "Eroded Fractal"
    case raise = "Raise", lower = "Lower", contrast = "Contrast", sharpen = "Sharpen", smooth = "Smooth",
        gaussianEdges = "Gaussian Edges", squareEdges = "Square Edges", roundEdges = "Round Edges", basicNoise =
        "Basic Noise", slopeNoise = "Slope Noise", heightNoise = "Height Noise", erode = "Erode", thermal = "Slump"
    case spikes = "Spikes", mounds = "Mounds", dampen = "Dampen", equalize = "Equalize", posterize = "Posterize",
        mosaic = "Mosaic", sawtooth = "Sawtooth", contours = "Subcontours"
    case blobs = "Blob Maker", reliefNoise = "Relief Noise", raiseEdges = "Raise Edges", plateaus = "Subplateaus",
        ridges = "Cross Ridges", ridges2 = "Cross Ridges 2", bubbles = "Bubble Ridges"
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
}
public enum LandForm: String, CaseIterable, Identifiable {
    case mountains = "Mountains", ridges = "Ridges", canyons = "Canyons", mesas = "Mesas", dunes = "Dunes", craters =
        "Craters", hills = "Rolling Hills", crystals = "Crystals", volcano = "Volcano", islands = "Islands";
    public var id: String { rawValue }
}

public func hash01(_ x: Int, _ y: Int, _ s: Int) -> Float {
    var h = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ s &* 1274126177);
    h = (h ^ (h >> 13)) &* 1274126177; h ^= h >> 16; return Float(h) / Float(UInt32.max)
}
func noise2(_ x: Float, _ y: Float, _ s: Int) -> Float {
    let xi = Int(floor(x)), yi = Int(floor(y)), fx = x - floor(x), fy = y - floor(y), u = fx * fx * (3 - 2 * fx),
        v = fy * fy * (3 - 2 * fy)
    let a = hash01(xi, yi, s), b = hash01(xi + 1, yi, s), c = hash01(xi, yi + 1, s), d = hash01(xi + 1, yi + 1, s);
    return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
}
func fbm(_ x: Float, _ y: Float, _ s: Int, _ oct: Int = 8, ridged: Bool = false) -> Float {
    var f: Float = 0, a: Float = 0.5, w: Float = 1, X = x, Y = y, tot: Float = 0
    for i in 0..<oct {
        var n = noise2(X, Y, s + i * 31);
        if ridged { n = 1 - abs(2 * n - 1); n *= n; f += a * n * w; w = min(1, n * 1.8) } else { f += a * n }; tot += a;
        a *= 0.5; let t = X; X = X * 1.62 + Y * 1.18; Y = Y * 1.62 - t * 1.18
    }
    return f / tot
}

public extension Terrain {
    static func flat(_ n: Int) -> Terrain { Terrain(n: n, h: [Float](repeating: 0, count: n * n)) }
    static func make(_ f: LandForm, n: Int = 256, seed: Int) -> Terrain {
        var t = flat(n); let k = 1 / Float(n - 1), ox = hash01(seed, 1, 7) * 900, oy = hash01(seed, 2, 7) * 900
        t.fill { i, j in
            let x = Float(i) * k, y = Float(j) * k, dx = x - 0.5, dy = y - 0.5, r = sqrt(dx * dx + dy * dy) * 2,
                X = x * 4 + ox, Y = y * 4 + oy
            let fall = max(0, 1 - r * r), island = fall * fall * (3 - 2 * fall)
            switch f {
            case .mountains:
                return (0.75 * fbm(X, Y, seed, 9, ridged: true) + 0.35 * fbm(X * 0.6, Y * 0.6, seed + 5)) * island
            case .ridges: return fbm(X * 0.5, Y * 2, seed, 9, ridged: true) * min(1, island * 2.2)
            case .canyons:
                let v = abs(2 * fbm(X * 0.6, Y * 0.6, seed, 6) - 1); let s = min(1, v * 6);
                return (0.12 + 0.75 * s * s * (3 - 2 * s) + 0.13 * fbm(X * 4, Y * 4, seed + 3)) * min(1, island * 5)
            case .mesas:
                let v = fbm(X * 0.7, Y * 0.7, seed, 6), s = max(0, min(1, (v - 0.5) * 14));
                let layers = floor(s * 5) / 5 * 0.8 + s * 0.2; return (layers * 0.8 + 0.12 * v) * min(1, island * 5)
            case .dunes:
                let w = X * 1.6 + 1.8 * fbm(X * 0.5, Y * 0.5, seed, 3); let p = w - floor(w);
                return (p < 0.75 ? p / 0.75 : (1 - p) * 4) * 0.45 * (0.5 + 0.7 * fbm(X * 0.5, Y, seed + 2, 3))
                    * min(1, island * 4)
            case .craters:
                var h = 0.35 + 0.15 * fbm(X, Y, seed);
                for c in 0..<24 {
                    let cx = hash01(c, 1, seed), cy = hash01(c, 2, seed),
                        cr = 0.03 + 0.13 * hash01(c, 3, seed) * hash01(c, 4, seed),
                        d = sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy)) / cr
                    ; if d < 2 { h += cr * 1.8 * (d < 1 ? d * d - 0.75 : 0.25 * exp(-(d - 1) * 4)) }
                }; return h * min(1, island * 5)
            case .hills: return 0.6 * fbm(X * 0.6, Y * 0.6, seed, 4) * min(1, island * 3)
            case .crystals:
                var h: Float = 0;
                for c in 0..<40 {
                    let a = hash01(c, 1, seed) * 6.28, q = 0.35 * sqrt(hash01(c, 2, seed)), cx = 0.5 + q * cos(a),
                        cy = 0.5 + q * sin(a), rr = 0.03 + 0.05 * hash01(c, 3, seed),
                        d = max(abs(x - cx), abs(y - cy), 0.7 * (abs(x - cx) + abs(y - cy))) / rr
                    ; h = max(h, (1 - q) * (0.4 + 0.6 * hash01(c, 4, seed)) * min(1, max(0, (1.25 - d) * 3)))
                }; return h
            case .volcano:
                let q = r + 0.08 * (fbm(X, Y, seed) - 0.5); let c = pow(max(0, 1 - q), 1.7);
                return min(c, 0.62 - c * 0.35) * 1.5 + 0.09 * fbm(X * 2, Y * 2, seed, 7, ridged: true) * island
            case .islands: return max(0, fbm(X * 0.7, Y * 0.7, seed, 8) - 0.45) * 1.8 * min(1, island * 3)
            }
        }
        t.normalize(to: f == .hills || f == .dunes ? 0.5 : 0.95); return t
    }
    mutating func fill(_ f: (Int, Int) -> Float) {
        let n = self.n
        h.withUnsafeMutableBufferPointer { p in
            let q = UncheckedBox(p);
            withoutActuallyEscaping(f) { g in
                let g = UncheckedBox(g);
                DispatchQueue.concurrentPerform(iterations: n) { j in for i in 0..<n { q.v[j * n + i] = g.v(i, j) } }
            }
        }
    }
    mutating func normalize(to top: Float = 1) {
        let lo = h.min() ?? 0, hi = h.max() ?? 1; guard hi > lo else { return };
        for i in h.indices { h[i] = (h[i] - lo) / (hi - lo) * top }
    }
    func at(_ i: Int, _ j: Int) -> Float { h[max(0, min(n - 1, j)) * n + max(0, min(n - 1, i))] }
    func sample(_ u: Float, _ v: Float) -> Float {
        let x = max(0, min(1, u)) * Float(n - 1), y = max(0, min(1, v)) * Float(n - 1), i = Int(x), j = Int(y),
            a = x - Float(i), b = y - Float(j)
        ; return (at(i, j) * (1 - a) + at(i + 1, j) * a) * (1 - b) + (at(i, j + 1) * (1 - a) + at(i + 1, j + 1) * a) * b
    }
    func resized(_ m: Int) -> Terrain {
        var t = self; t.n = m; t.h = [Float](repeating: 0, count: m * m); let k = 1 / Float(m - 1);
        t.fill { sample(Float($0) * k, Float($1) * k) }; return t
    }
    func blurred(_ passes: Int = 1) -> [Float] {
        var t = self
        for _ in 0..<passes {
            let s = t;
            t.fill { i, j in
                (s.at(i, j) * 4 + (s.at(i - 1, j) + s.at(i + 1, j) + s.at(i, j - 1) + s.at(i, j + 1)) * 2
                    + s.at(i - 1, j - 1) + s.at(i + 1, j - 1) + s.at(i - 1, j + 1) + s.at(i + 1, j + 1)) / 16
            }
        }
        return t.h
    }
    /// Apply a tool; `amount` 0...1 mixes the result in, `mask` limits it to a painted selection.
    mutating func apply(_ tool: TerrainTool, amount: Float = 0.5, seed: Int = 1, mask: [Float]? = nil) {
        let s = self, n = self.n, N = Float(n - 1), scale = Float(n) / 256
        func edge(_ i: Int, _ j: Int) -> (Float, Float) {
            let x = abs(Float(i) / N * 2 - 1), y = abs(Float(j) / N * 2 - 1);
            return (1 - max(x, y), 1 - min(1, sqrt(x * x + y * y)))
        }
        func slope(_ i: Int, _ j: Int) -> Float {
            let a = s.at(i + 1, j) - s.at(i - 1, j), b = s.at(i, j + 1) - s.at(i, j - 1);
            return min(1, sqrt(a * a + b * b) * N / 16)
        }
        func smoothstep(_ x: Float) -> Float { let t = max(0, min(1, x)); return t * t * (3 - 2 * t) }
        var full = false  // tools that replace the canvas rather than mixing into it
        switch tool {
        case .invert: fill { 1 - s.at($0, $1) }; full = true
        case .flatten: h = [Float](repeating: 0, count: n * n); full = true
        case .fractal: h = Terrain.make(.mountains, n: n, seed: seed).h; full = true
        case .eroded:
            var t = Terrain.make(.mountains, n: n, seed: seed); t.hydraulic(drops: n * n / 3, seed: seed);
            t.normalize(to: 0.95); h = t.h; full = true
        case .raise: fill { s.at($0, $1) + 0.2 }
        case .lower: fill { s.at($0, $1) - 0.2 }
        case .contrast: fill { (s.at($0, $1) - 0.5) * 1.6 + 0.5 }
        case .sharpen: let b = s.blurred(2); fill { s.at($0, $1) * 2.5 - b[$1 * n + $0] * 1.5 }
        case .smooth: h = s.blurred(max(2, Int(6 * scale)))
        case .gaussianEdges: fill { s.at($0, $1) * smoothstep(edge($0, $1).1 * 1.6) }
        case .squareEdges: fill { s.at($0, $1) * smoothstep(edge($0, $1).0 * 6) }
        case .roundEdges: fill { s.at($0, $1) * smoothstep(edge($0, $1).1 * 7) }
        case .basicNoise: fill { s.at($0, $1) + (hash01($0, $1, seed) - 0.5) * 0.12 }
        case .slopeNoise: fill { s.at($0, $1) + (hash01($0, $1, seed) - 0.5) * 0.25 * slope($0, $1) }
        case .heightNoise: fill { s.at($0, $1) + (hash01($0, $1, seed) - 0.5) * 0.25 * s.at($0, $1) }
        case .erode: hydraulic(drops: n * n / 4, seed: seed)
        case .thermal: thermal(passes: 24)
        case .spikes:
            fill { i, j in
                let v = s.at(i, j); return v + (hash01(i / 3, j / 3, seed) > 0.9 ? 0.35 * v : 0)
            }
        case .mounds: let b = s.blurred(max(3, Int(8 * scale))); fill { max(b[$1 * n + $0], s.at($0, $1) * 0.85) }
        case .dampen: let m = s.h.reduce(0, +) / Float(s.h.count); fill { m + (s.at($0, $1) - m) * 0.4 }
        case .equalize:
            var hist = [Int](repeating: 0, count: 1024); for v in s.h { hist[max(0, min(1023, Int(v * 1023)))] += 1 };
            var c = 0;
            let cdf = hist.map { x -> Float in
                c += x; return Float(c) / Float(n * n)
            }; fill { cdf[max(0, min(1023, Int(s.at($0, $1) * 1023)))] }
        case .posterize: fill { (s.at($0, $1) * 8).rounded(.down) / 8 }
        case .mosaic: let q = max(2, Int(12 * scale)); fill { s.at($0 / q * q + q / 2, $1 / q * q + q / 2) }
        case .sawtooth:
            fill {
                let v = s.at($0, $1) * 3; return v - floor(v)
            }
        case .contours:
            fill {
                let v = s.at($0, $1); return v + 0.025 * sin(v * 2 * .pi * 14)
            }
        case .blobs:
            fill { i, j in
                let x = Float(i) / N * 7, y = Float(j) / N * 7; var m: Float = 0;
                for dj in -1...1 {
                    for di in -1...1 {
                        let cx = Int(x) + di, cy = Int(y) + dj, ex = Float(cx) + hash01(cx, cy, seed) - x,
                            ey = Float(cy) + hash01(cx, cy, seed + 1) - y
                        ; m = max(m, 1 - (ex * ex + ey * ey) * 1.6)
                    }
                }; return max(s.at(i, j), sqrt(max(0, m)) * 0.7)
            }
        case .reliefNoise:
            fill { i, j in s.at(i, j) + 0.3 * (fbm(Float(i) / N * 14, Float(j) / N * 14, seed, 5) - 0.5) }
        case .raiseEdges: fill { max(s.at($0, $1), 1 - smoothstep(edge($0, $1).0 * 8)) }
        case .plateaus:
            fill {
                let v = s.at($0, $1) * 6, f = v - floor(v); return (floor(v) + smoothstep((f - 0.55) * 3)) / 6
            }
        case .ridges:
            fill { i, j in s.at(i, j) + 0.12 * (1 - abs(sin(Float(i + j) / N * .pi * 12))) * (0.4 + s.at(i, j)) }
        case .ridges2:
            fill { i, j in
                s.at(i, j) + 0.1 * (1 - abs(sin(Float(i) / N * .pi * 14))) * (1 - abs(sin(Float(j) / N * .pi * 14)))
            }
        case .bubbles:
            fill { i, j in
                let v = s.at(i, j); return v + 0.07 * abs(sin(v * .pi * 9))
            }
        }
        let r = h, amt = full ? 1 : amount * 2
        for i in h.indices { h[i] = max(0, min(1, s.h[i] + (r[i] - s.h[i]) * amt * (mask?[i] ?? 1))) }
    }
    /// Droplets pick up soil where water speeds up and drop it where it slows.
    mutating func hydraulic(drops: Int, seed: Int) {
        var r = SplitMix(UInt64(bitPattern: Int64(seed))); let n = self.n, S = Float(n)
        h.withUnsafeMutableBufferPointer { h in
            for _ in 0..<drops {
                var x = Float.random(in: 1..<S - 2, using: &r), y = Float.random(in: 1..<S - 2, using: &r),
                    dx: Float = 0, dy: Float = 0, v: Float = 1, w: Float = 1, soil: Float = 0
                for _ in 0..<40 {
                    let i = Int(x), j = Int(y), u = x - Float(i), t = y - Float(j), k = j * n + i;
                    let a = h[k], b = h[k + 1], c = h[k + n], d = h[k + n + 1]
                    let gx = (b - a) * (1 - t) + (d - c) * t, gy = (c - a) * (1 - u) + (d - b) * u,
                        h0 = a * (1 - u) * (1 - t) + b * u * (1 - t) + c * (1 - u) * t + d * u * t
                    dx = dx * 0.1 - gx * 0.9; dy = dy * 0.1 - gy * 0.9; let l = sqrt(dx * dx + dy * dy);
                    if l < 1e-7 { break }; dx /= l; dy /= l; x += dx; y += dy
                    guard x >= 1, y >= 1, x < S - 2, y < S - 2 else { break }
                    let I = Int(x), J = Int(y), U = x - Float(I), T = y - Float(J), K = J * n + I,
                        h1 =
                            h[K] * (1 - U) * (1 - T) + h[K + 1] * U * (1 - T) + h[K + n] * (1 - U) * T + h[K + n + 1]
                            * U * T, dh = h1 - h0
                    let cap = max(-dh, 0.0004) * v * w * 5; var q: Float
                    if soil > cap || dh > 0 {
                        q = dh > 0 ? min(dh, soil) : (soil - cap) * 0.3; soil -= q
                    } else {
                        q = -min((cap - soil) * 0.3, -dh); soil -= q
                    }
                    h[k] += q * (1 - u) * (1 - t); h[k + 1] += q * u * (1 - t); h[k + n] += q * (1 - u) * t;
                    h[k + n + 1] += q * u * t
                    v = sqrt(max(0, v * v - dh * 40)); w *= 0.985
                }
            }
        }
        let b = blurred(1); for i in h.indices { h[i] = max(0, min(1, h[i] * 0.6 + b[i] * 0.4)) }
    }
    mutating func thermal(passes: Int) {
        let talus = 1.4 / Float(n)
        for _ in 0..<passes {
            let s = self;
            fill { i, j in
                let c = s.at(i, j); var d: Float = 0;
                for (a, b) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let e = s.at(i + a, j + b) - c; if abs(e) > talus { d += (e - (e > 0 ? talus : -talus)) * 0.2 }
                }; return c + d
            }
        }
    }
    /// Remap heights through a curve given as 0...1 control values.
    mutating func filter(_ curve: [Float], blend: Float) {
        let m = Float(curve.count - 1);
        for i in h.indices {
            let x = max(0, min(1, h[i])) * m, k = min(Int(x), curve.count - 2);
            let y = curve[k] + (curve[k + 1] - curve[k]) * (x - Float(k)); h[i] += (y - h[i]) * blend
        }
    }
    enum PaintMode: String, CaseIterable, Identifiable {
        case raise = "Raise", lower = "Lower", level = "Level", smooth = "Smooth", noise = "Noise", erode = "Erode",
            unpaint = "Restore";
        public var id: String { rawValue }
    }
    mutating func paint(
        at p: SIMD2<Float>, radius: Float, softness: Float, flow: Float, level: Float, mode: PaintMode,
        original: [Float]? = nil
    ) {
        let s = self, N = Float(n - 1), R = max(1, radius * N), cx = p.x * N, cy = p.y * N
        for j in max(0, Int(cy - R))...max(0, min(n - 1, Int(cy + R))) {
            for i in max(0, Int(cx - R))...max(0, min(n - 1, Int(cx + R))) {
                let d = sqrt((Float(i) - cx) * (Float(i) - cx) + (Float(j) - cy) * (Float(j) - cy)) / R;
                guard d < 1 else { continue }
                let w = flow * (d < 1 - softness ? 1 : (1 - d) / max(softness, 1e-3)), k = j * n + i; var v = s.h[k]
                switch mode {
                case .raise: v += w * 0.06
                case .lower: v -= w * 0.06
                case .level: v += (level - v) * w
                case .smooth: v += ((s.at(i - 1, j) + s.at(i + 1, j) + s.at(i, j - 1) + s.at(i, j + 1)) / 4 - v) * w
                case .noise: v += (hash01(i, j, Int(cx * 13 + cy)) - 0.5) * w * 0.08
                case .erode:
                    let lo = min(s.at(i - 1, j), s.at(i + 1, j), s.at(i, j - 1), s.at(i, j + 1));
                    v += (lo - v) * w * 0.7
                case .unpaint: if let o = original, o.count == h.count { v += (o[k] - v) * w }
                }
                h[k] = max(0, min(1, v))
            }
        }
    }
    /// Triangle mesh in the unit box. `error` > 0 merges flat areas (adaptive tessellation).
    func mesh(grid: Int, error: Float = 0) -> Mesh {
        var m = Mesh(); let g = max(2, min(grid, n)); var map: [Int: UInt32] = [:]
        func v(_ i: Int, _ j: Int) -> UInt32 {
            let k = j * g + i; if let e = map[k] { return e };
            let u = Float(i) / Float(g - 1), w = Float(j) / Float(g - 1);
            m.positions.append(V3(u - 0.5, sample(u, w) - 0.5, w - 0.5)); m.uvs.append(SIMD2(u, w));
            map[k] = UInt32(m.positions.count - 1); return map[k]!
        }
        func clipped(_ i: Int, _ j: Int) -> Bool {
            let y = sample(Float(i) / Float(g - 1), Float(j) / Float(g - 1)); return y < clipLow || y > clipHigh
        }
        func quad(_ i: Int, _ j: Int, _ s: Int) {
            let a = min(i + s, g - 1), b = min(j + s, g - 1); guard a > i, b > j else { return }
            if s > 1 {
                let c = [
                    sample(Float(i) / Float(g - 1), Float(j) / Float(g - 1)),
                    sample(Float(a) / Float(g - 1), Float(j) / Float(g - 1)),
                    sample(Float(i) / Float(g - 1), Float(b) / Float(g - 1)),
                    sample(Float(a) / Float(g - 1), Float(b) / Float(g - 1)),
                ]
                var worst: Float = 0;
                for y in j...b {
                    for x in i...a {
                        let u = Float(x - i) / Float(a - i), w = Float(y - j) / Float(b - j);
                        worst = max(
                            worst,
                            abs(
                                (c[0] * (1 - u) + c[1] * u) * (1 - w) + (c[2] * (1 - u) + c[3] * u) * w
                                    - sample(Float(x) / Float(g - 1), Float(y) / Float(g - 1))))
                    }
                }
                if worst > error {
                    let k = s / 2; quad(i, j, k); quad(i + k, j, k); quad(i, j + k, k); quad(i + k, j + k, k); return
                }
            }
            if clipped(i, j) && clipped(a, b) { return }
            // fan around the border so neighbours of a different size share every vertex (no cracks)
            if s == 1 || error == 0 { m.triangles += [v(i, j), v(i, b), v(a, j), v(a, j), v(i, b), v(a, b)]; return }
            let cx = (i + a) / 2, cy = (j + b) / 2, c = v(cx, cy); var ring: [UInt32] = []
            for y in j..<b { ring.append(v(i, y)) }; for x in i..<a { ring.append(v(x, b)) };
            for y in stride(from: b, to: j, by: -1) { ring.append(v(a, y)) };
            for x in stride(from: a, to: i, by: -1) { ring.append(v(x, j)) }
            for q in ring.indices { m.triangles += [c, ring[q], ring[(q + 1) % ring.count]] }
        }
        let step = error > 0 ? 16 : 1
        for j in stride(from: 0, to: g - 1, by: step) {
            for i in stride(from: 0, to: g - 1, by: step) { quad(i, j, step) }
        }
        m.computeNormals(); return m
    }
}
struct UncheckedBox<T>: @unchecked Sendable { let v: T; init(_ v: T) { self.v = v } }
