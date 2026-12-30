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
    /// Cheap sky can give way to glass in one round. Send at most two full sets of paths before checking again.
    func rounds(for paths: Int) -> Int { min(rounds, 2 * Self.most / max(1, paths)) }

    private let limit: Int

    /// Volumes and beams take many steps for each ray, so such a scene starts with few paths and gets more while there is time.
    init(steps: Bool = false) {
        limit = steps ? Self.most / 4 : Self.most
        paths = steps ? 2048 : limit
    }
    /// The next submission is ready before the last one ends, so the time belongs to the rounds and the paths that it had.
    mutating func took(_ seconds: Double, rounds had: Int, paths then: Int) {
        let round = max(seconds, 1e-6) / Double(had) * Double(paths) / Double(then), fit = Self.goal / round
        if then == paths && paths < limit && fit >= 2 {
            paths *= 2
            rounds = max(1, min(had, Int(fit / 2)))
        } else {
            rounds = max(1, min(Self.mostRounds, Int(min(Double(had) * 2, fit))))
            if had == 1 && fit < 0.5 { fewerPaths() }
        }
    }
    /// macOS stopped a submission.
    mutating func stopped() {
        if rounds > 1 { rounds /= 2 } else { fewerPaths() }
    }
    /// Counts from the next pass on, because the paths that are under way have to end.
    private mutating func fewerPaths() { paths = max(1024, paths / 2) }
}
