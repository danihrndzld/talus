import ModelIO
import simd

/// Reads OBJ, STL, PLY and USD files with Apple's Model I/O.
enum ModelIOReader {
    static func read(_ url: URL) -> Mesh {
        let asset = MDLAsset(url: url)
        asset.loadTextures()
        var out = Mesh()
        for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self) { add(mesh, to: &out) }
        return out
    }
    private static func add(_ mesh: MDLMesh, to out: inout Mesh) {
        guard let points = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3)
        else { return }
        let first = UInt32(out.positions.count), toWorld = mesh.transform?.matrix ?? matrix_identity_float4x4
        out.positions += floats(points, 3, count: mesh.vertexCount).map { toWorld.point(V3($0[0], $0[1], $0[2])) }
        if let uv = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributeTextureCoordinate, as: .float2) {
            out.uvs += floats(uv, 2, count: mesh.vertexCount).map { SIMD2($0[0], $0[1]) }
        } else {
            out.uvs += repeatElement(.zero, count: mesh.vertexCount)
        }
        for case let part as MDLSubmesh in mesh.submeshes ?? [] { out.triangles += triangles(part, first: first) }
    }
    /// Model I/O frees a buffer that nobody holds, even while its memory is being read.
    private static func floats(_ a: MDLVertexAttributeData, _ width: Int, count: Int) -> [[Float]] {
        withExtendedLifetime(a) {
            let start = a.dataStart, stride = a.stride
            return (0..<count).map { i in
                (0..<width).map { start.loadUnaligned(fromByteOffset: i * stride + $0 * 4, as: Float.self) }
            }
        }
    }
    private static func triangles(_ part: MDLSubmesh, first: UInt32) -> [UInt32] {
        let buffer = part.indexBuffer(asIndexType: .uInt32)
        let i = withExtendedLifetime(buffer) {
            let bytes = buffer.map().bytes
            return (0..<part.indexCount).map {
                first &+ bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)
            }
        }
        switch part.geometryType {
        case .triangles: return i
        case .quads:
            let corners = [0, 1, 2, 0, 2, 3]
            return stride(from: 0, to: i.count - 3, by: 4).flatMap { (quad: Int) -> [UInt32] in
                corners.map { i[quad + $0] }
            }
        default: return []
        }
    }
}
