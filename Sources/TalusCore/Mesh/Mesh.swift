import Foundation
import simd

public struct Mesh: Codable, Equatable {
    public var positions: [V3] = [], normals: [V3] = [], uvs: [SIMD2<Float>] = [], triangles: [UInt32] = [],
        smooth = true
    public init() {}
    enum CodingKeys: CodingKey { case p, n, u, t, smooth }
    static func pack(_ f: [Float]) -> Data {
        let d = f.withUnsafeBytes { Data($0) }; return (try? (d as NSData).compressed(using: .lzfse) as Data) ?? d
    }
    static func unpack(_ d: Data, _ b: Budget?) throws -> [Float] {
        let r = try inflate(d, b);
        return r.withUnsafeBytes { b in
            (0..<b.count / 4).map { b.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
        }
    }
    public init(from d: Decoder) throws {
        let b = d.userInfo[Budget.key] as? Budget, c = try d.container(keyedBy: CodingKeys.self),
            p = try Self.unpack(c.decode(Data.self, forKey: .p), b),
            n = try Self.unpack(c.decode(Data.self, forKey: .n), b),
            u = try Self.unpack(c.decode(Data.self, forKey: .u), b)
        positions = stride(from: 0, to: p.count - p.count % 3, by: 3).map { V3(p[$0], p[$0 + 1], p[$0 + 2]) };
        normals = stride(from: 0, to: n.count - n.count % 3, by: 3).map { V3(n[$0], n[$0 + 1], n[$0 + 2]) };
        uvs = stride(from: 0, to: u.count - u.count % 2, by: 2).map { SIMD2(u[$0], u[$0 + 1]) }
        triangles = try Self.unpack(c.decode(Data.self, forKey: .t), b).map(\.bitPattern);
        smooth = try c.decode(Bool.self, forKey: .smooth)
        guard positions.allSatisfy({ length($0).isFinite }), triangles.count % 3 == 0,
            triangles.allSatisfy({ Int($0) < positions.count })
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .t, in: c, debugDescription: "Mesh has missing or invalid vertices")
        }
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self);
        try c.encode(Self.pack(positions.flatMap { [$0.x, $0.y, $0.z] }), forKey: .p);
        try c.encode(Self.pack(normals.flatMap { [$0.x, $0.y, $0.z] }), forKey: .n);
        try c.encode(Self.pack(uvs.flatMap { [$0.x, $0.y] }), forKey: .u);
        try c.encode(Self.pack(triangles.map { Float(bitPattern: $0) }), forKey: .t);
        try c.encode(smooth, forKey: .smooth)
    }
}
