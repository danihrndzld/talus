/// Holds what people drag at the places that it touches, until they pull it well away.
public struct Magnet {
    /// A place on the way of the drag, in the same measure as the drag itself.
    public struct Contact: Equatable {
        public var id: String, at: Float
        /// Nothing passes a stop from above, like the ground.
        public var stops: Bool
        public init(_ id: String, _ at: Float, stops: Bool = false) {
            self.id = id
            self.at = at
            self.stops = stops
        }
    }
    /// The contact that holds now.
    public private(set) var held: String?
    /// How near a contact catches and how far it lets go, in points of the screen.
    private let grab: Float, keep: Float
    /// How far the pointer and the thing itself were from each contact after the last move.
    private var pulled: [String: Float] = [:], placed: [String: Float] = [:]

    /// What touches at the start is held, but does not count as a catch. Contacts that are not in `start` can catch at once.
    public init(_ start: [Contact] = [], grab: Float = 8, keep: Float = 24) {
        self.grab = grab
        self.keep = keep
        held = start.first { abs($0.at) <= Self.touching }?.id
        remember(start, 0, 0)
    }
    static let touching: Float = 0.05
    private mutating func remember(_ c: [Contact], _ wanted: Float, _ at: Float) {
        pulled = Dictionary(c.map { ($0.id, wanted - $0.at) }, uniquingKeysWith: { a, _ in a })
        placed = Dictionary(c.map { ($0.id, at - $0.at) }, uniquingKeysWith: { a, _ in a })
    }

    /// Where the thing goes when the pointer pulls it to `wanted`, and whether something just caught it.
    /// `point` is how much one point of the screen moves it. `free` ignores every contact.
    public mutating func move(_ wanted: Float, _ now: [Contact], point: Float, free: Bool = false)
        -> (at: Float, caught: Bool)
    {
        let before = held
        var at = wanted
        held = nil
        if !free {
            let grab = self.grab * point, keep = self.keep * point
            var hold = now.first { $0.id == before && abs(wanted - $0.at) <= keep }
            hold = hold ?? sticky(wanted, now, grab, keep)
            at = hold?.at ?? wanted
            if let stop = stop(at, now) {
                at = stop.at
                hold = stop
            }
            held = hold?.id
        }
        remember(now, wanted, at)
        return (at, held != nil && held != before)
    }
    /// The first contact on the way that the pointer comes near, or passes without going far.
    private func sticky(_ wanted: Float, _ now: [Contact], _ grab: Float, _ keep: Float) -> Contact? {
        func was(_ c: Contact) -> Float { pulled[c.id] ?? .infinity }
        return now.filter { c in
            let gap = wanted - c.at, was = was(c)
            let near = abs(gap) <= grab && abs(gap) < abs(was)
            let passed = was.isFinite && was * gap < 0 && abs(gap) <= keep
            return near || passed
        }.min { abs(was($0)) < abs(was($1)) }
    }
    /// The highest stop that the thing was above and would now be below.
    private func stop(_ at: Float, _ now: [Contact]) -> Contact? {
        now.filter { $0.stops && at < $0.at && (placed[$0.id] ?? -1) >= -Self.touching }.max { $0.at < $1.at }
    }
}
