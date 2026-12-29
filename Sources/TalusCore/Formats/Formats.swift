import Foundation

public enum FormatError: LocalizedError {
    case unsupported(String), damaged(String);
    public var errorDescription: String? {
        switch self {
        case .unsupported(let e): "Talus cannot read .\(e) files.";
        case .damaged(let w): "The file could not be read: \(w)."
        }
    }
}

/// Every file format that Talus reads or writes, chosen by extension.
public enum Formats {
    public static let meshIn = ["obj", "stl", "ply", "usdz", "usdc", "usda", "3ds", "dxf", "lwo", "lwob", "wrl"]
    public static let heightIn = ["pgm", "dem", "png", "jpg", "jpeg", "tif", "tiff", "bmp", "gif", "heic"]
    public static let meshOut = ["obj", "stl", "dxf", "wrl", "usda"]
    public static let heightOut = ["pgm", "png"]

    /// Readers may return anything that parses. This is the one place that refuses a mesh the app could not use.
    public static func readMesh(_ url: URL) throws -> Mesh {
        let m = try parse(url)
        guard !m.triangles.isEmpty else { throw FormatError.damaged("it contains no polygons") }
        guard m.triangles.allSatisfy({ Int($0) < m.positions.count }) else {
            throw FormatError.damaged("polygons refer to missing points")
        }
        guard m.positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
            throw FormatError.damaged("a point has no valid position")
        }
        return m
    }
    private static func parse(_ url: URL) throws -> Mesh {
        func text() throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }
        func bytes() throws -> Bytes { Bytes(try Data(contentsOf: url)) }
        switch url.pathExtension.lowercased() {
        case "obj", "stl", "ply", "usdz", "usdc", "usda": return ModelIOReader.read(url)
        case "3ds": return try ThreeDSReader.read(bytes())
        case "dxf": return try DXFReader.read(text())
        case "lwo", "lwob": return try LightWaveReader.read(bytes())
        case "wrl": return try VRMLReader.read(text())
        case let e: throw FormatError.unsupported(e)
        }
    }
    public static func writeMesh(_ m: Mesh, _ url: URL) throws {
        let name = url.deletingPathExtension().lastPathComponent
        let text = try MeshWriter(m).text(url.pathExtension.lowercased(), name: name)
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    /// One mesh for the given objects in world space.
    /// Booleans, lights and infinite planes have no triangles and are left out.
    public static func mesh(of ids: Set<UUID>, in s: Scene, terrainGrid: Int = 257, adaptive: Float = 0) -> Mesh {
        let worlds = s.worlds(), all = ids.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) }
        func shape(_ o: Object) -> Mesh? {
            switch o.kind {
            case .mesh: o.mesh.flatMap { s.meshes[$0] }
            case .terrain: o.terrain?.mesh(grid: terrainGrid, error: adaptive)
            default: Mesh.primitive(o)
            }
        }
        var out = Mesh()
        for o in s.objects where all.contains(o.id) && !o.hidden {
            if let m = shape(o), let world = worlds[o.id] { out.add(m, world) }
        }
        out.computeNormals()
        return out
    }
}
