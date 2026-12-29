import Foundation
import simd

/// Writes one mesh as text, in each format that Talus exports.
struct MeshWriter {
    private let mesh: Mesh
    private let corners: [[Int]]

    init(_ mesh: Mesh) {
        self.mesh = mesh
        corners = stride(from: 0, to: mesh.triangles.count, by: 3).map { t in
            (0..<3).map { Int(mesh.triangles[t + $0]) }
        }
    }
    func text(_ format: String, name: String) throws -> String {
        switch format {
        case "obj": obj(name)
        case "stl": stl()
        case "dxf": dxf()
        case "wrl": vrml()
        case "usda": usda()
        default: throw FormatError.unsupported(format)
        }
    }

    private func number(_ v: Float) -> String { String(format: "%.6g", v) }
    private func list(_ p: V3, _ separator: String = " ") -> String {
        [p.x, p.y, p.z].map(number).joined(separator: separator)
    }

    private func obj(_ name: String) -> String {
        let hasUV = mesh.uvs.count == mesh.positions.count, hasNormals = mesh.normals.count == mesh.positions.count
        var s = "o \(name)\n" + mesh.positions.map { "v \(list($0))\n" }.joined()
        if hasUV { s += mesh.uvs.map { "vt \(number($0.x)) \(number($0.y))\n" }.joined() }
        if hasNormals { s += mesh.normals.map { "vn \(list($0))\n" }.joined() }
        /// Position, texture and normal share one index, which counts from 1.
        func corner(_ i: Int) -> String {
            switch (hasUV, hasNormals) {
            case (true, true): " \(i + 1)/\(i + 1)/\(i + 1)"
            case (true, false): " \(i + 1)/\(i + 1)"
            case (false, true): " \(i + 1)//\(i + 1)"
            case (false, false): " \(i + 1)"
            }
        }
        return s + corners.map { "f" + $0.map(corner).joined() + "\n" }.joined()
    }
    private func stl() -> String {
        let facets = corners.map { triangle in
            let p = triangle.map { mesh.positions[$0] }, c = cross(p[1] - p[0], p[2] - p[0])
            let normal = length(c) > 0 ? normalize(c) : V3(0, 1, 0)
            return "facet normal \(list(normal))\nouter loop\n" + p.map { "vertex \(list($0))\n" }.joined()
                + "endloop\nendfacet\n"
        }
        return "solid talus\n" + facets.joined() + "endsolid talus\n"
    }
    /// DXF has Z up, so Y and Z trade places and each face turns the other way. A triangle repeats its last corner.
    private func dxf() -> String {
        let faces = corners.map { c in
            "0\n3DFACE\n8\nTALUS\n"
                + [c[0], c[2], c[1], c[1]].enumerated().map { k, i in
                    let p = mesh.positions[i]
                    return "\(10 + k)\n\(number(p.x))\n\(20 + k)\n\(number(p.z))\n\(30 + k)\n\(number(p.y))\n"
                }.joined()
        }
        return "0\nSECTION\n2\nENTITIES\n" + faces.joined() + "0\nENDSEC\n0\nEOF\n"
    }
    private func vrml() -> String {
        let points = mesh.positions.map { list($0) }.joined(separator: ",\n")
        let faces = corners.map { "\($0[0]), \($0[1]), \($0[2]), -1" }.joined(separator: ",\n")
        return "#VRML V2.0 utf8\n"
            + "Shape { appearance Appearance { material Material { diffuseColor 0.7 0.7 0.7 } } "
            + "geometry IndexedFaceSet { solid FALSE creaseAngle 1.0 coord Coordinate { point [\n"
            + points + "\n] } coordIndex [\n" + faces + "\n] } }\n"
    }
    private func usda() -> String {
        let counts = repeatElement("3", count: corners.count).joined(separator: ", ")
        let indices = mesh.triangles.map(String.init).joined(separator: ", ")
        let points = mesh.positions.map { "(\(list($0, ", ")))" }.joined(separator: ", ")
        return """
            #usda 1.0
            (
                upAxis = "Y"
            )
            def Mesh "Talus"
            {
                int[] faceVertexCounts = [\(counts)]
                int[] faceVertexIndices = [\(indices)]
                point3f[] points = [\(points)]
                uniform token subdivisionScheme = "none"
            }

            """
    }
}
