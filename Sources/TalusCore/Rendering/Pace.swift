/// How much work goes to the GPU at once: enough to keep it busy, and short enough for macOS to draw the screen in between.
struct Pace {
    /// Seconds that one submission should take.
    static let goal = 0.008
    /// Paths that the GPU follows at the same time.
    private(set) var paths: Int
    static let most = 131_072
    static let mostRounds = 64
    /// Rounds in one submission. Each takes every path one bounce further.
    private(set) var rounds = 1

    /// Volumes and beams take many steps for each ray, so such a scene starts with fewer paths.
    init(steps: Bool = false) { paths = steps ? Self.most / 4 : Self.most }
    /// The next submission is ready before the last one ends, so the time belongs to the number of rounds that it had.
    mutating func took(_ seconds: Double, rounds had: Int) {
        let fit = Double(had) * Self.goal / max(seconds, 1e-6)
        rounds = max(1, min(Self.mostRounds, Int(min(Double(had) * 2, fit))))
        if had == 1 && seconds > 2 * Self.goal { fewerPaths() }
    }
    /// macOS stopped a submission.
    mutating func stopped() {
        if rounds > 1 { rounds /= 2 } else { fewerPaths() }
    }
    /// Counts from the next pass on.
    private mutating func fewerPaths() { paths = max(1024, paths / 2) }
}
