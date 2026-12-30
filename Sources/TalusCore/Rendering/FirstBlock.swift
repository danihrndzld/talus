/// The size of the blocks in the first pass of a live picture: as fine as this Mac draws in about 30 ms, so a drag stays smooth.
public struct FirstBlock {
    public private(set) var side = 16
    public init() {}
    /// Learns from a first pass. Blocks of half the side take up to three times as long, so 15 ms become at most the 45 that still look smooth.
    public mutating func took(_ seconds: Double) {
        if seconds > 0.045 { side = min(16, side * 2) } else if seconds < 0.015 { side = max(1, side / 2) }
    }
}
