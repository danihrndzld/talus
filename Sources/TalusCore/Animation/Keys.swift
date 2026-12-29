import Foundation

public struct Key<T: Codable & Equatable>: Codable, Equatable {
    public var t: Double, v: T
    public init(t: Double, v: T) {
        self.t = t
        self.v = v
    }
}
public struct ObjectValues: Codable, Equatable {
    public var xf = Xform(), pathPosition: Float = 0, torusRadius: Float = 0, clipLow: Float = 0, clipHigh: Float = 1
}
extension ObjectValues {
    init(_ o: Object) {
        self.init(
            xf: o.xf, pathPosition: o.pathPosition, torusRadius: o.torusRadius, clipLow: o.terrain?.clipLow ?? 0,
            clipHigh: o.terrain?.clipHigh ?? 1)
    }
}
/// The property groups that can move over time. The raw value is the name on screen.
public enum TrackKind: String {
    case transform = "Transform", material = "Material", light = "Light", terrain = "Terrain", camera = "Camera"
    case sky = "Sky"
}
public enum TrackKeys: Codable, Equatable {
    case object([Key<ObjectValues>]), material([Key<MaterialValues>]), light([Key<LightValues>])
    case terrain([Key<Terrain>]), camera([Key<CameraValues>]), sky([Key<SkyValues>])

    public var kind: TrackKind {
        switch self {
        case .object: .transform
        case .material: .material
        case .light: .light
        case .terrain: .terrain
        case .camera: .camera
        case .sky: .sky
        }
    }
    public var times: [Double] {
        switch self {
        case .object(let k): k.map(\.t)
        case .material(let k): k.map(\.t)
        case .light(let k): k.map(\.t)
        case .terrain(let k): k.map(\.t)
        case .camera(let k): k.map(\.t)
        case .sky(let k): k.map(\.t)
        }
    }
    public mutating func move(_ i: Int, to t: Double) { edit(Move(i: i, t: max(0, t))) }
    public mutating func remove(_ i: Int) { edit(Remove(i: i)) }
    public mutating func scale(_ s: Double) { edit(Scale(s: s)) }

    /// Adds keys of the same kind, in place of the ones closer to them than `gap` seconds.
    mutating func add(_ new: TrackKeys, gap: Double) {
        switch (self, new) {
        case (.object(let a), .object(let b)): self = .object(Self.joined(a, b, gap))
        case (.material(let a), .material(let b)): self = .material(Self.joined(a, b, gap))
        case (.light(let a), .light(let b)): self = .light(Self.joined(a, b, gap))
        case (.terrain(let a), .terrain(let b)): self = .terrain(Self.joined(a, b, gap))
        case (.camera(let a), .camera(let b)): self = .camera(Self.joined(a, b, gap))
        case (.sky(let a), .sky(let b)): self = .sky(Self.joined(a, b, gap))
        default: break
        }
    }
    private static func joined<T>(_ old: [Key<T>], _ new: [Key<T>], _ gap: Double) -> [Key<T>] {
        let kept = old.filter { k in !new.contains { abs(k.t - $0.t) <= gap } }
        return (kept + new).sorted { $0.t < $1.t }
    }
    private mutating func edit(_ e: some KeyEdit) {
        switch self {
        case .object(let k): self = .object(e.edited(k))
        case .material(let k): self = .material(e.edited(k))
        case .light(let k): self = .light(e.edited(k))
        case .terrain(let k): self = .terrain(e.edited(k))
        case .camera(let k): self = .camera(e.edited(k))
        case .sky(let k): self = .sky(e.edited(k))
        }
    }
}
/// A change that works on keys of any kind.
private protocol KeyEdit { func edited<T>(_ k: [Key<T>]) -> [Key<T>] }
private struct Move: KeyEdit {
    let i: Int, t: Double
    func edited<T>(_ k: [Key<T>]) -> [Key<T>] {
        guard k.indices.contains(i) else { return k }
        var k = k
        k[i].t = t
        return k.sorted { $0.t < $1.t }
    }
}
private struct Remove: KeyEdit {
    let i: Int
    func edited<T>(_ k: [Key<T>]) -> [Key<T>] { k.enumerated().filter { $0.offset != i }.map(\.element) }
}
private struct Scale: KeyEdit {
    let s: Double
    func edited<T>(_ k: [Key<T>]) -> [Key<T>] { k.map { Key(t: $0.t * s, v: $0.v) } }
}
public struct Track: Codable, Equatable, Identifiable {
    public var id: UUID, object: UUID?, keys: TrackKeys
    /// Time map: evenly spaced outputs (0...1) over the animation; a straight ramp leaves time unchanged.
    public var curve: [Float] = timeCurves[0].1
    public init(object: UUID?, keys: TrackKeys) {
        id = UUID()
        self.object = object
        self.keys = keys
    }
}
