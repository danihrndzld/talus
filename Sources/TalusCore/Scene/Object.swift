import Foundation
import simd

public enum Kind: String, Codable, CaseIterable, Identifiable {
    case sphere, torus, cylinder, cube, pyramid, cone, disc, square, terrain, mesh, plane, slab, light, group, path
    public var id: String { rawValue }
    var gpu: UInt32? {
        switch self {
        case .sphere: 0;
        case .torus: 1;
        case .cylinder: 2;
        case .cube: 3;
        case .pyramid: 4;
        case .cone: 5;
        case .disc: 6;
        case .square: 7;
        case .terrain: 8;
        case .mesh: 9;
        case .plane: 10;
        case .slab: 11;
        default: nil
        }
    }
    public var symbol: String {
        switch self {
        case .sphere: "circle.fill";
        case .torus: "circle.circle";
        case .cylinder: "cylinder.fill";
        case .cube: "cube.fill";
        case .pyramid: "pyramid.fill";
        case .cone: "cone.fill";
        case .disc: "circle";
        case .square: "square";
        case .terrain: "mountain.2.fill";
        case .mesh: "diamond.fill";
        case .plane: "water.waves";
        case .slab: "square.stack.3d.down.right";
        case .light: "lightbulb.fill";
        case .group: "folder";
        case .path: "point.topleft.down.to.point.bottomright.curvepath"
        }
    }
}
public enum BooleanOp: Int, Codable, CaseIterable, Identifiable {
    case neutral, positive, negative, intersect; public var id: Int { rawValue };
    public var label: String { "\(self)".capitalized }
}
public enum LightKind: Int, Codable, CaseIterable, Identifiable {
    case radial, spot, squareSpot, squareParallel, roundParallel; public var id: Int { rawValue };
    public var label: String { ["Radial", "Spotlight", "Square Spotlight", "Parallel", "Round Parallel"][rawValue] }
}
public struct LightValues: Codable, Equatable {
    public var color = V3(1, 0.95, 0.85), intensity: Float = 1.2, range: Float = 40, softness: Float = 0.2,
        visible: Float = 0
    ; public init() {}
}
public struct Light: Codable, Equatable {
    public var kind = LightKind.radial, v = LightValues(), falloff = 2, castShadows = true, volumeShadows = false,
        gel: Texture? = nil
    public init(_ k: LightKind = .radial) { kind = k }
}
public struct Object: Codable, Equatable, Identifiable {
    public var id = UUID(), name: String, kind: Kind, xf = Xform(), parent: UUID? = nil, material = Material()
    public var boolean = BooleanOp.neutral, transferMaterial = false, hidden = false, locked = false, showBox = false,
        family = 0
    public var torusRadius: Float = 0.25, terrain: Terrain? = nil, mesh: UUID? = nil, light: Light? = nil
    public var points: [V3] = [], closed = false  // path
    public var target: UUID? = nil  // tracking
    public var followPath: UUID? = nil, pathPosition: Float = 0, alignToPath = false
    public var inheritMove = true, inheritRotate = true, inheritScale = true
    public var loop = LoopMode.once, url = ""  // url: used by the HTML image map
    public init(_ kind: Kind, _ name: String? = nil, _ xf: Xform = Xform()) {
        self.kind = kind; self.name = name ?? kind.rawValue.capitalized; self.xf = xf
    }
}
public enum LoopMode: Int, Codable, CaseIterable, Identifiable {
    case once, `repeat`, pendulum, circular; public var id: Int { rawValue };
    public var label: String { ["One Shot", "Repeat", "Pendulum", "Circular"][rawValue] }
}
public let familyColors: [V3] = [
    V3(0.62, 0.66, 0.7), V3(0.95, 0.45, 0.35), V3(0.98, 0.7, 0.25), V3(0.85, 0.85, 0.3), V3(0.45, 0.8, 0.4),
    V3(0.3, 0.75, 0.75), V3(0.35, 0.55, 0.95), V3(0.7, 0.45, 0.9), V3(0.95, 0.5, 0.75),
]
