import Foundation
import simd

/// Reads 3DFACE and POLYLINE entities from a text DXF file.
struct DXFReader {
    /// One entity: its name and the values that follow it, by group code.
    private struct Entity {
        var name = "", values: [Int: Float] = [:], flags = 0

        /// DXF has Z up, so Y and Z trade places.
        func point(_ k: Int = 0) -> V3? {
            guard let x = values[10 + k], let y = values[20 + k] else { return nil }
            return V3(x, values[30 + k] ?? 0, y)
        }
        /// Counts and indices. Anything that is not a whole number in range is missing.
        func whole(_ code: Int) -> Int? { values[code].flatMap { Int(exactly: $0) } }
    }
    private enum Flag { static let grid = 16, onlyFace = 128, hasPosition = 64 }

    private var mesh = Mesh()
    private var points: [V3] = []
    private var grid: (rows: Int, columns: Int)?

    static func read(_ text: String) throws -> Mesh {
        var reader = DXFReader()
        for e in try entities(text) { reader.add(e) }
        let size = reader.mesh.positions.map { simd_reduce_max(abs($0)) }.max() ?? 0
        reader.mesh.weld(max(1e-6, size * 1e-5))
        return reader.mesh
    }
    private init() {}

    private static func entities(_ text: String) throws -> [Entity] {
        let lines = text.split(omittingEmptySubsequences: false) { $0.isNewline }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var all = [Entity()]
        for i in stride(from: 0, to: lines.count - 1, by: 2) {
            guard let code = Int(lines[i]) else {
                throw FormatError.damaged("line \(i + 1) is not a DXF group code")
            }
            let value = lines[i + 1]
            if code == 0 {
                all.append(Entity(name: value))
            } else if code == 70 {
                all[all.count - 1].flags = Int(value) ?? 0
            } else if let x = Float(value), abs(x) < 1e30 {
                all[all.count - 1].values[code] = x
            }
        }
        return all
    }
    private mutating func add(_ e: Entity) {
        switch e.name {
        case "3DFACE": addFace((0..<4).compactMap { e.point($0) })
        case "POLYLINE":
            points = []
            grid = e.flags & Flag.grid != 0 ? (e.whole(71) ?? 0, e.whole(72) ?? 0) : nil
        case "VERTEX": addVertex(e)
        case "SEQEND": addGrid()
        default: break
        }
    }
    private mutating func addVertex(_ e: Entity) {
        guard e.flags & Flag.onlyFace != 0, e.flags & Flag.hasPosition == 0 else {
            if let p = e.point() { points.append(p) }
            return
        }
        // Indices count from 1, and a negative one only hides the edge.
        let corners = (71...74).compactMap { e.whole($0)?.magnitude }.filter { $0 > 0 && $0 <= UInt(points.count) }
        addFace(corners.map { points[Int($0) - 1] })
    }
    private mutating func addGrid() {
        guard let (rows, columns) = grid, rows > 1, columns > 1, rows <= points.count, columns <= points.count,
            points.count >= rows * columns
        else { return }
        for i in 0..<rows - 1 {
            for j in 0..<columns - 1 {
                let a = i * columns + j, b = a + columns
                addFace([points[a], points[a + 1], points[b + 1], points[b]])
            }
        }
    }
    private mutating func addFace(_ corners: [V3]) {
        guard corners.count >= 3 else { return }
        let b = UInt32(mesh.positions.count)
        mesh.positions += corners
        mesh.triangles += [b, b + 2, b + 1]
        if corners.count > 3, corners[3] != corners[2] { mesh.triangles += [b, b + 3, b + 2] }
    }
}
