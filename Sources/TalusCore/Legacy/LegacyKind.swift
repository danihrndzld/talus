/// The shape codes in the child list of a Bryce 4 group.
enum LegacyKind: String {
    case sphere = "sphr", cube, cylinder = "cylr", cone, pyramid = "pyra", torus = "toru", plane = "plne", slab
    case square = "sqre", group = "grou", lattice = "symh", disc, circle = "circ"

    init?(code: String) {
        if code.hasPrefix("dis") { self = .disc } else { self.init(rawValue: code) }
    }

    /// The start of a default name in Bryce, such as "Sphere 3" or "Brick 1".
    private static let names: [(String, LegacyKind)] = [
        ("sph", .sphere), ("ellip", .sphere), ("cub", .cube), ("brick", .cube), ("cyl", .cylinder), ("con", .cone),
        ("pyr", .pyramid), ("tor", .torus), ("water", .plane), ("ground", .plane), ("cloud", .plane),
        ("slab", .slab), ("dis", .disc), ("squ", .square), ("pic", .square),
    ]
    init(name: String) {
        let byStart = Self.names.first { name.hasPrefix($0.0) }?.1
        self = byStart ?? (name.contains("plane") ? .plane : .cube)
    }

    var shape: Kind? {
        switch self {
        case .sphere: .sphere
        case .cube: .cube
        case .cylinder: .cylinder
        case .cone: .cone
        case .pyramid: .pyramid
        case .torus: .torus
        case .plane: .plane
        case .slab: .slab
        case .square: .square
        case .group: .group
        case .disc, .circle: .disc
        case .lattice: nil
        }
    }
    /// Bryce draws each kind of light with one of its shapes.
    var light: LightKind? {
        switch self {
        case .sphere: .radial
        case .cone: .spot
        case .pyramid: .squareSpot
        case .cube: .squareParallel
        case .cylinder: .roundParallel
        default: nil
        }
    }
    func apply(to o: inout Object) {
        if let light, o.kind == .light { o.light?.kind = light }
        if self == .lattice { o.terrain?.lattice = true }
        let hasOwnData: Set<Kind> = [.light, .mesh, .terrain, .path]
        if let shape, !hasOwnData.contains(o.kind) { o.kind = shape }
    }
}
