import Foundation

public extension Terrain {
    enum PaintMode: String, CaseIterable, Identifiable {
        case raise = "Raise", lower = "Lower", level = "Level", smooth = "Smooth", noise = "Noise", erode = "Erode"
        case unpaint = "Restore"
        public var id: String { rawValue }
    }
    /// One dab of the brush at p (0...1). `radius` is a share of the terrain; `original` is what Restore brings back.
    mutating func paint(
        at p: SIMD2<Float>, radius: Float, softness: Float, flow: Float, level: Float, mode: PaintMode,
        original: [Float]? = nil
    ) {
        let s = self, size = Float(n - 1), R = max(1, radius * size), cx = p.x * size, cy = p.y * size
        let before = original.flatMap { $0.count == h.count ? $0 : nil }
        for j in samples(around: cy, R) {
            for i in samples(around: cx, R) {
                let dx = Float(i) - cx, dy = Float(j) - cy, d = sqrt(dx * dx + dy * dy) / R
                guard d < 1 else { continue }
                let w = flow * (d < 1 - softness ? 1 : (1 - d) / max(softness, 1e-3)), k = j * n + i, v = s.h[k]
                let change: Float =
                    switch mode {
                    case .raise: w * 0.06
                    case .lower: -(w * 0.06)
                    case .level: (level - v) * w
                    case .smooth: (s.average(i, j) - v) * w
                    case .noise: (hash01(i, j, Int(cx * 13 + cy)) - 0.5) * w * 0.08
                    case .erode: (s.lowest(i, j) - v) * w * 0.7
                    case .unpaint: before.map { ($0[k] - v) * w } ?? 0
                    }
                h[k] = max(0, min(1, v + change))
            }
        }
    }
    /// Columns or rows within R of c, without the ones outside the terrain.
    private func samples(around c: Float, _ R: Float) -> Range<Int> {
        let first = min(n, max(0, Int(c - R)))
        return first..<max(first, min(n, Int(c + R) + 1))
    }
    private func average(_ i: Int, _ j: Int) -> Float {
        (at(i - 1, j) + at(i + 1, j) + at(i, j - 1) + at(i, j + 1)) / 4
    }
    private func lowest(_ i: Int, _ j: Int) -> Float {
        min(at(i - 1, j), at(i + 1, j), at(i, j - 1), at(i, j + 1))
    }
}
