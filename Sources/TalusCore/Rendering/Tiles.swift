import Metal

struct Tile {
    var x: Int, y: Int, w: Int, h: Int
    /// This tile in parts of at most n × n pixels, the first one last, so that `popLast` takes them in order.
    func cut(_ n: Int) -> [Tile] {
        let parts = stride(from: y, to: y + h, by: n).flatMap { y in
            stride(from: x, to: x + w, by: n).map { x in
                Tile(x: x, y: y, w: min(n, self.x + w - x), h: min(n, self.y + h - y))
            }
        }
        return parts.reversed()
    }
}
/// Side of a tile in pixels: it halves when one takes too long and doubles again when they run fast.
struct TileSize {
    private(set) var side = 64
    /// Coarse passes draw one colour per block, so the same work covers more pixels.
    func side(block: Int) -> Int { side * max(1, min(block, 8)) }
    mutating func took(_ seconds: Double) {
        if seconds > 0.01 { side = max(32, side / 2) } else if seconds < 0.002 { side = min(64, side * 2) }
    }
    mutating func stopped() { side = max(16, side / 2) }
}
