import Foundation

/// Bounds-checked reads from a binary file. Reading past the end gives 0, and the reader then finds nothing to add.
struct Bytes {
    let data: [UInt8]
    var count: Int { data.count }

    init(_ d: Data) { data = [UInt8](d) }

    func little16(_ at: Int) -> Int { at + 2 <= count ? Int(data[at]) | Int(data[at + 1]) << 8 : 0 }
    func little32(_ at: Int) -> Int { little16(at) | little16(at + 2) << 16 }
    func littleFloat(_ at: Int) -> Float { Float(bitPattern: UInt32(little32(at))) }

    func big16(_ at: Int) -> Int { at + 2 <= count ? Int(data[at]) << 8 | Int(data[at + 1]) : 0 }
    func big32(_ at: Int) -> Int { big16(at) << 16 | big16(at + 2) }
    func bigFloat(_ at: Int) -> Float { Float(bitPattern: UInt32(big32(at))) }

    /// The four-letter name of a chunk, or an empty string past the end.
    func tag(_ at: Int) -> String { at + 4 <= count ? String(decoding: data[at..<at + 4], as: UTF8.self) : "" }
}

extension Mesh {
    /// Splits a flat polygon into triangles that share its first corner.
    mutating func addPolygon(_ corners: [UInt32]) {
        guard corners.count > 2 else { return }
        for k in 1..<corners.count - 1 { triangles += [corners[0], corners[k], corners[k + 1]] }
    }
}
