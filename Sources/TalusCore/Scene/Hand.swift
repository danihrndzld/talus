import Foundation

/// Something that people drag: how far it went and what holds it there.
public struct Hand {
    /// A side of its box that touches something.
    public struct Hold {
        public let axis: Int
        let id: String
        /// Whether it is the side toward the positive end of the axis.
        public var high: Bool { id.hasSuffix("+") }
    }
    private let around: Surroundings
    private var magnets: [Magnet], carrier: String?
    public private(set) var at = V3(), holds: [Hold] = []
    /// How many points of the screen the pointer is ahead of it.
    public private(set) var pull: Float = 0

    public init(_ s: Scene, moving: Set<UUID>) {
        let around = Surroundings(s, moving: moving)
        self.around = around
        magnets = (0..<3).map { Magnet(around.contacts($0, moved: .zero)) }
        carrier = around.support(moved: .zero)?.id
    }

    /// Moves it to `wanted`, or to what holds it near there, and tells whether something just caught it.
    /// `point` is how much one point of the screen moves it on each axis. What slides `level` follows the land.
    @discardableResult public mutating func move(
        _ wanted: V3, along axes: [Int], point: V3, level: Bool, free: Bool = false
    ) -> Bool {
        var caught = false
        at = V3(wanted.x, at.y, wanted.z)
        holds = []
        pull = 0
        // the height comes last because it depends on the place
        for i in [0, 2] + (level ? [] : [1]) where axes.contains(i) {
            let r = magnets[i].move(wanted[i], around.contacts(i, moved: at), point: point[i], free: free)
            at[i] = r.at
            caught = caught || r.caught
            if let id = magnets[i].held {
                holds.append(Hold(axis: i, id: id))
                pull = max(pull, abs(wanted[i] - r.at) / point[i])
            }
        }
        if !axes.contains(1) || free { at.y = wanted.y }
        return level && !free ? slide() || caught : caught
    }
    private mutating func slide() -> Bool {
        let s = around.support(moved: at), before = carrier
        at.y = s?.at ?? 0
        carrier = s?.id
        if let s, abs(s.at) > Magnet.touching { holds.append(Hold(axis: 1, id: s.id)) }
        return carrier != nil && carrier != before
    }
    /// What it touches, in words.
    public var words: String? {
        holds.isEmpty ? nil : holds.map { around.words($0.id, moved: at) }.joined(separator: ", ")
    }
}
