import Foundation
import simd

/// Reads the indexed face sets of a VRML 2 file.
enum VRMLReader {
    static func read(_ source: String) throws -> Mesh {
        guard source.hasPrefix("#VRML") else { throw FormatError.damaged("missing VRML signature") }
        let text = source.split(whereSeparator: \.isNewline)
            .map { $0.split(separator: "#", omittingEmptySubsequences: false).first ?? "" }
            .joined(separator: " ")
        var mesh = Mesh(), at = text.startIndex
        while let points = numbers(in: text, after: "point", from: at),
            let indices = numbers(in: text, after: "coordIndex", from: points.end)
        {
            at = indices.end
            try add(points.values, indices.values, to: &mesh)
        }
        return mesh
    }
    /// The bracketed list that follows a field name.
    private static func numbers(in text: String, after field: String, from start: String.Index)
        -> (values: [Float], end: String.Index)?
    {
        guard let name = text.range(of: field, range: start..<text.endIndex),
            let open = text[name.upperBound...].firstIndex(of: "["), let close = text[open...].firstIndex(of: "]")
        else { return nil }
        let list = text[text.index(after: open)..<close]
        return (list.split { " ,\t".contains($0) }.compactMap { Float($0) }, close)
    }
    private static func add(_ p: [Float], _ indices: [Float], to mesh: inout Mesh) throws {
        let first = mesh.positions.count
        for k in stride(from: 0, to: p.count - 2, by: 3) { mesh.positions.append(V3(p[k], p[k + 1], p[k + 2])) }
        for polygon in indices.split(separator: -1) {
            mesh.addPolygon(
                try polygon.map {
                    guard let i = Int(exactly: $0), i >= 0, i < mesh.positions.count - first else {
                        throw FormatError.damaged("polygons refer to missing points")
                    }
                    return UInt32(first + i)
                })
        }
    }
}
