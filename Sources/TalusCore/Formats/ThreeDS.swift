import simd

/// Reads the points and faces of a 3D Studio file, which is a tree of chunks.
struct ThreeDSReader {
    private enum Chunk {
        static let main = 0x4D4D, editor = 0x3D3D, object = 0x4000, mesh = 0x4100, points = 0x4110, faces = 0x4120
    }
    private static let header = 6
    /// Real files nest four levels. A hostile one could nest until the stack runs out.
    private static let deepest = 16

    private let bytes: Bytes
    private var mesh = Mesh()
    private var firstPoint = 0

    static func read(_ bytes: Bytes) throws -> Mesh {
        guard bytes.count > header, bytes.little16(0) == Chunk.main else {
            throw FormatError.damaged("missing 3DS signature")
        }
        var reader = ThreeDSReader(bytes: bytes)
        try reader.walk(0..<bytes.count, depth: 0)
        return reader.mesh
    }
    private init(bytes: Bytes) { self.bytes = bytes }

    private mutating func walk(_ range: Range<Int>, depth: Int) throws {
        guard depth < Self.deepest else { throw FormatError.damaged("its 3DS chunks are nested too deeply") }
        var at = range.lowerBound
        while at + Self.header <= range.upperBound {
            let length = bytes.little32(at + 2)
            guard length >= Self.header else { return }
            let body = at + Self.header..<min(range.upperBound, at + length)
            try read(bytes.little16(at), body, depth: depth)
            at += length
        }
    }
    private mutating func read(_ id: Int, _ body: Range<Int>, depth: Int) throws {
        switch id {
        case Chunk.main, Chunk.editor, Chunk.mesh: try walk(body, depth: depth + 1)
        case Chunk.object:
            let nameEnd = bytes.data[body].firstIndex(of: 0) ?? body.upperBound
            try walk(min(nameEnd + 1, body.upperBound)..<body.upperBound, depth: depth + 1)
        case Chunk.points: addPoints(body)
        case Chunk.faces: addFaces(body)
        default: break
        }
    }
    private func items(_ body: Range<Int>, size: Int) -> [Int] {
        let count = min(bytes.little16(body.lowerBound), max(0, body.count - 2) / size)
        return (0..<count).map { body.lowerBound + 2 + $0 * size }
    }
    /// 3DS has Z up, so Y and Z trade places here and the corners of each face turn the other way below.
    private mutating func addPoints(_ body: Range<Int>) {
        firstPoint = mesh.positions.count
        mesh.positions += items(body, size: 12).map {
            V3(bytes.littleFloat($0), bytes.littleFloat($0 + 8), bytes.littleFloat($0 + 4))
        }
    }
    private mutating func addFaces(_ body: Range<Int>) {
        for at in items(body, size: 8) {
            mesh.triangles += [at, at + 4, at + 2].map { UInt32(firstPoint + bytes.little16($0)) }
        }
    }
}
