import Compression
import Foundation

/// How many bytes one file may still decompress to, shared by all its meshes and terrains.
final class Budget { static let key = CodingUserInfoKey(rawValue: "budget")!; var left = 1 << 30 }
/// Decompresses data from a file, and stops as soon as it grows past `limit` bytes or uses up the budget of the file.
func inflate(_ d: Data, limit: Int = .max, _ budget: Budget?) throws -> Data {
    guard !d.isEmpty else { return d }; let limit = min(limit, budget?.left ?? Budget().left)
    var at = d.startIndex, out = Data();
    let f = try InputFilter<Data>(.decompress, using: .lzfse) { n in
        let e = min(at + n, d.endIndex); defer { at = e }; return at < e ? d[at..<e] : nil
    }
    while let part = try f.readData(ofLength: 1 << 16), !part.isEmpty {
        out.append(part); if out.count > limit { throw CocoaError(.fileReadTooLarge) }
    }
    budget?.left -= out.count; return out
}
