import Foundation

public struct Terrain: Codable, Equatable {
    public var n: Int, h: [Float], clipLow: Float = 0, clipHigh: Float = 1, solid = true, lattice = false, smooth = true
    public init(n: Int, h: [Float]) { self.n = n; self.h = h }
    enum CodingKeys: CodingKey { case n, data, clipLow, clipHigh, solid, lattice, smooth }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self); n = try c.decode(Int.self, forKey: .n)
        guard (2...8192).contains(n) else {
            throw DecodingError.dataCorruptedError(forKey: .n, in: c, debugDescription: "Terrain size is out of range")
        }
        let raw = try inflate(c.decode(Data.self, forKey: .data), limit: n * n * 2, d.userInfo[Budget.key] as? Budget)
        guard raw.count == n * n * 2 else {
            throw DecodingError.dataCorruptedError(
                forKey: .data, in: c, debugDescription: "Height data does not match its size")
        }
        h = raw.withUnsafeBytes { b in
            (0..<raw.count / 2).map {
                Float(UInt16(littleEndian: b.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self))) / 65535
            }
        }
        clipLow = try c.decode(Float.self, forKey: .clipLow); clipHigh = try c.decode(Float.self, forKey: .clipHigh);
        solid = try c.decode(Bool.self, forKey: .solid); lattice = try c.decode(Bool.self, forKey: .lattice);
        smooth = try c.decode(Bool.self, forKey: .smooth)
    }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self); try c.encode(n, forKey: .n)
        let raw = h.map { UInt16((max(0, min(1, $0)) * 65535).rounded()).littleEndian }.withUnsafeBytes { Data($0) }
        try c.encode((raw as NSData).compressed(using: .lzfse) as Data, forKey: .data)
        try c.encode(clipLow, forKey: .clipLow); try c.encode(clipHigh, forKey: .clipHigh);
        try c.encode(solid, forKey: .solid); try c.encode(lattice, forKey: .lattice);
        try c.encode(smooth, forKey: .smooth)
    }
}
