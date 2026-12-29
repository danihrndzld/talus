import Foundation
import simd

/// The maths of the handles and the selection rectangle, in points of the screen.
public enum Handle {
    public typealias Point = SIMD2<Float>

    /// How far a point is from a line through several points.
    public static func distance(_ p: Point, to line: [Point]) -> Float {
        zip(line, line.dropFirst()).map { a, b in
            let d = b - a, t = dot(p - a, d) / max(dot(d, d), 1e-9)
            return length(p - (a + d * max(0, min(1, t))))
        }.min() ?? .infinity
    }
    /// A place on the ring around an axis (0 to 2). The angle grows the way that an object turns.
    public static func onRing(_ c: V3, axis: Int, radius: Float, angle: Float) -> V3 {
        var p = c
        p[(axis + 1) % 3] += cos(angle) * radius
        p[(axis + 2) % 3] += sin(angle) * radius
        return p
    }
    /// Radians that a drag turns a ring. `along` is how the grabbed place moves on the screen for each radian.
    /// A ring seen from its edge moves little there, so it counts as at least 20 points.
    public static func turn(_ drag: Point, along: Point) -> Float { dot(drag, along) / max(dot(along, along), 400) }

    /// Whether a rectangle holds at least half of an outline's box, so land behind small objects is not caught too.
    public static func holds(_ low: Point, _ high: Point, _ outline: [Point]) -> Bool {
        guard let first = outline.first else { return false }
        let a = outline.reduce(first, simd_min), b = outline.reduce(first, simd_max),
            size = simd_max(b - a, Point(1, 1))
        let shared = simd_max(simd_min(high, a + size) - simd_max(low, a), .zero)
        return shared.x * shared.y >= size.x * size.y / 2
    }
}
