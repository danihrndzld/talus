import Foundation
import ModelIO
import simd
import CoreGraphics
import UniformTypeIdentifiers

public enum FormatError: LocalizedError {
    case unsupported(String), damaged(String);
    public var errorDescription: String? {
        switch self {
        case .unsupported(let e): "Talus cannot read .\(e) files.";
        case .damaged(let w): "The file could not be read: \(w)."
        }
    }
}

public enum Formats {
    public static let meshIn = ["obj", "stl", "ply", "usdz", "usdc", "usda", "3ds", "dxf", "lwo", "lwob", "wrl"],
        heightIn = ["pgm", "dem", "png", "jpg", "jpeg", "tif", "tiff", "bmp", "gif", "heic"],
        meshOut = ["obj", "stl", "dxf", "wrl", "usda"], heightOut = ["pgm", "png"]

    public static func readMesh(_ url: URL) throws -> Mesh {
        let e = url.pathExtension.lowercased(); var m: Mesh
        switch e {
        case "obj", "stl", "ply", "usdz", "usdc", "usda": m = try modelIO(url)
        case "3ds": m = try threeDS([UInt8](Data(contentsOf: url)))
        case "dxf": m = try dxf(String(decoding: Data(contentsOf: url), as: UTF8.self))
        case "lwo", "lwob": m = try lwo([UInt8](Data(contentsOf: url)))
        case "wrl": m = try vrml(String(decoding: Data(contentsOf: url), as: UTF8.self))
        default: throw FormatError.unsupported(e)
        }
        guard !m.triangles.isEmpty else { throw FormatError.damaged("it contains no polygons") }
        guard m.triangles.allSatisfy({ Int($0) < m.positions.count }),
            m.positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
        else { throw FormatError.damaged("polygons refer to missing points") }
        return m
    }
    static func modelIO(_ url: URL) throws -> Mesh {
        let a = MDLAsset(url: url); a.loadTextures(); var out = Mesh()
        for x in a.childObjects(of: MDLMesh.self) {
            guard let q = x as? MDLMesh,
                let p = q.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3)
            else { continue };
            let base = UInt32(out.positions.count), t = q.transform?.matrix ?? matrix_identity_float4x4
            for i in 0..<q.vertexCount {
                let f = p.dataStart.advanced(by: i * p.stride);
                out.positions.append(
                    t.point(
                        V3(
                            f.loadUnaligned(as: Float.self), f.loadUnaligned(fromByteOffset: 4, as: Float.self),
                            f.loadUnaligned(fromByteOffset: 8, as: Float.self))))
            }
            let uv = q.vertexAttributeData(forAttributeNamed: MDLVertexAttributeTextureCoordinate, as: .float2);
            for i in 0..<q.vertexCount {
                out.uvs.append(
                    uv.map {
                        let f = $0.dataStart.advanced(by: i * $0.stride);
                        return SIMD2(
                            f.loadUnaligned(as: Float.self), f.loadUnaligned(fromByteOffset: 4, as: Float.self))
                    } ?? .zero)
            }
            for s in (q.submeshes as? [MDLSubmesh]) ?? [] {
                // the map does not keep its buffer alive, so without this the indices are read from freed memory
                let buffer = s.indexBuffer(asIndexType: .uInt32),
                    id = withExtendedLifetime(buffer) {
                        let b = buffer.map();
                        return (0..<s.indexCount).map {
                            base &+ b.bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)
                        }
                    }
                if s.geometryType == .triangles {
                    out.triangles += id
                } else if s.geometryType == .quads {
                    for k in stride(from: 0, to: id.count - 3, by: 4) {
                        out.triangles += [id[k], id[k + 1], id[k + 2], id[k], id[k + 2], id[k + 3]]
                    }
                }
            }
        }
        return out
    }
    static func threeDS(_ d: [UInt8]) throws -> Mesh {
        var out = Mesh(); func u16(_ o: Int) -> Int { o + 2 <= d.count ? Int(d[o]) | Int(d[o + 1]) << 8 : 0 };
        func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 };
        func f(_ o: Int) -> Float { Float(bitPattern: UInt32(truncatingIfNeeded: u32(o))) }
        guard d.count > 6, u16(0) == 0x4D4D else { throw FormatError.damaged("missing 3DS signature") }; var base = 0
        func walk(_ a: Int, _ b: Int) {
            var p = a;
            while p + 6 <= b {
                let id = u16(p), len = u32(p + 2), e = min(b, p + len); guard len >= 6 else { return }; let q = p + 6
                switch id {
                case 0x4D4D, 0x3D3D, 0x4100: walk(q, e);
                case 0x4000: var s = q; while s < e, d[s] != 0 { s += 1 }; walk(s + 1, e)
                case 0x4110:
                    base = out.positions.count;
                    for i in 0..<min(u16(q), (e - q - 2) / 12) {
                        let o = q + 2 + i * 12; out.positions.append(V3(f(o), f(o + 8), f(o + 4)))
                    }
                case 0x4120:
                    for i in 0..<min(u16(q), (e - q - 2) / 8) {
                        let o = q + 2 + i * 8;
                        out.triangles += [u16(o), u16(o + 4), u16(o + 2)].map { UInt32(base + $0) }
                    }
                default: break
                }; p += len
            }
        }
        walk(0, d.count); return out
    }
    static func dxf(_ s: String) throws -> Mesh {
        let L = s.split(omittingEmptySubsequences: false) { $0.isNewline }.map {
            $0.trimmingCharacters(in: .whitespaces)
        }; var m = Mesh(), ent = "", v = [Int: Float](), flags = 0, poly: [V3] = [], grid = false, M = 0, N = 0
        func p(_ k: Int) -> V3? {
            guard let x = v[10 + k], let y = v[20 + k] else { return nil }; return V3(x, v[30 + k] ?? 0, y)
        }
        func face(_ q: [V3]) {
            let b = UInt32(m.positions.count); m.positions += q; m.triangles += [b, b + 2, b + 1];
            if q.count > 3, q[3] != q[2] { m.triangles += [b, b + 3, b + 2] }
        }
        func flush() {
            if ent == "3DFACE" {
                let q = (0..<4).compactMap(p); if q.count >= 3 { face(q) }
            } else if ent == "POLYLINE" {
                poly = []; grid = flags & 16 != 0; M = Int(v[71] ?? 0); N = Int(v[72] ?? 0)
            } else if ent == "VERTEX" {
                if flags & 128 != 0, flags & 64 == 0 {
                    let id = (71...74).compactMap { v[$0].map { abs(Int($0)) } }.filter { $0 > 0 && $0 <= poly.count };
                    if id.count >= 3 { face(id.map { poly[$0 - 1] }) }
                } else if let q = p(0) {
                    poly.append(q)
                }
            } else if ent == "SEQEND", grid, M > 1, N > 1, M < 100_000, N < 100_000, poly.count >= M * N {
                for i in 0..<M - 1 {
                    for j in 0..<N - 1 {
                        face([poly[i * N + j], poly[i * N + j + 1], poly[(i + 1) * N + j + 1], poly[(i + 1) * N + j]])
                    }
                }
            }
        }
        for i in stride(from: 0, to: L.count - 1, by: 2) {
            guard let c = Int(L[i]) else { throw FormatError.damaged("line \(i + 1) is not a DXF group code") };
            if c == 0 {
                flush(); ent = L[i + 1]; v = [:]; flags = 0
            } else if c == 70 {
                flags = Int(L[i + 1]) ?? 0
            } else if let x = Float(L[i + 1]), abs(x) < 1e30 {
                v[c] = x
            }
        }
        flush();
        m.weld(max(1e-6, m.positions.map { max(abs($0.x), abs($0.y), abs($0.z)) }.max().map { $0 * 1e-5 } ?? 1e-6));
        return m
    }
    static func lwo(_ d: [UInt8]) throws -> Mesh {
        var m = Mesh(); func u16(_ o: Int) -> Int { o + 2 <= d.count ? Int(d[o]) << 8 | Int(d[o + 1]) : 0 };
        func u32(_ o: Int) -> Int { u16(o) << 16 | u16(o + 2) };
        func t(_ o: Int) -> String { o + 4 <= d.count ? String(decoding: d[o..<o + 4], as: UTF8.self) : "" }
        guard t(0) == "FORM", ["LWOB", "LWO2"].contains(t(8)) else {
            throw FormatError.damaged("missing LightWave signature")
        }; let two = t(8) == "LWO2"; var p = 12, base = 0
        while p + 8 <= d.count {
            let n = u32(p + 4), a = p + 8, e = min(d.count, a + n);
            if t(p) == "PNTS" {
                base = m.positions.count;
                for i in 0..<(e - a) / 12 {
                    let q = (0..<3).map { Float(bitPattern: UInt32(u32(a + i * 12 + $0 * 4))) };
                    m.positions.append(V3(q[0], q[1], q[2]))
                }
            } else if t(p) == "POLS" {
                var o = two ? a + 4 : a; if two && t(a) != "FACE" { p = e + n % 2; continue };
                while o + 2 <= e {
                    let c = u16(o) & (two ? 0x3FF : 0xFFFF); o += 2; var id: [UInt32] = [];
                    for _ in 0..<c where o < e {
                        if two && d[o] == 0xFF {
                            id.append(UInt32(base + (u32(o) & 0xFFFFFF))); o += 4
                        } else {
                            id.append(UInt32(base + u16(o))); o += 2
                        }
                    }; if !two { if u16(o) > 0x7FFF { o += 2 }; o += 2 };
                    if id.count > 2 { for k in 1..<id.count - 1 { m.triangles += [id[0], id[k], id[k + 1]] } }
                }
            }
            p = a + n + n % 2
        }
        return m
    }
    static func vrml(_ s: String) throws -> Mesh {
        guard s.hasPrefix("#VRML") else { throw FormatError.damaged("missing VRML signature") }; var m = Mesh();
        let text = s.split(whereSeparator: \.isNewline).map {
            $0.split(separator: "#", omittingEmptySubsequences: false).first ?? ""
        }.joined(separator: " ")
        func numbers(after key: String, from i: String.Index) -> ([Float], String.Index)? {
            guard let k = text.range(of: key, range: i..<text.endIndex),
                let a = text[k.upperBound...].firstIndex(of: "["), let b = text[a...].firstIndex(of: "]")
            else { return nil };
            return (text[text.index(after: a)..<b].split { " ,\t".contains($0) }.compactMap { Float($0) }, b)
        }
        var i = text.startIndex;
        while let (p, a) = numbers(after: "point", from: i) {
            i = a; let base = m.positions.count;
            guard let (f, b) = numbers(after: "coordIndex", from: a) else { break }; i = b;
            for k in stride(from: 0, to: p.count - 2, by: 3) { m.positions.append(V3(p[k], p[k + 1], p[k + 2])) };
            for q in f.split(separator: -1) where q.count > 2 {
                let q = q.map { UInt32(max(0, $0)) + UInt32(base) };
                for k in 1..<q.count - 1 { m.triangles += [q[0], q[k], q[k + 1]] }
            }
        }
        return m
    }
    public static func readHeights(_ url: URL, size: Int? = nil) throws -> Terrain {
        let d = try Data(contentsOf: url); let e = url.pathExtension.lowercased(); var t: Terrain
        if e == "pgm" {
            t = try pgm([UInt8](d))
        } else if e == "dem" {
            t = try dem(String(decoding: d, as: UTF8.self))
        } else {
            guard let i = decodeImage(d) else { throw FormatError.unsupported(e) };
            t = heights(from: i, size: size ?? 512)
        }
        return size.map { t.resized($0) } ?? t
    }
    public static func heights(from i: CGImage, size n: Int) -> Terrain {
        var b = [UInt16](repeating: 0, count: n * n);
        b.withUnsafeMutableBytes {
            let c = CGContext(
                data: $0.baseAddress, width: n, height: n, bitsPerComponent: 16, bytesPerRow: n * 2,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue);
            c?.interpolationQuality = .high; c?.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
        }; return Terrain(n: n, h: b.map { Float($0) / 65535 })
    }
    static func square(_ v: [Float], _ w: Int, _ h: Int) -> Terrain {
        let n = max(16, min(4096, max(w, h))); var t = Terrain.flat(n);
        t.fill { i, j in
            let x = Float(i) / Float(n - 1) * Float(w - 1), y = Float(j) / Float(n - 1) * Float(h - 1), a = Int(x),
                b = Int(y), c = min(a + 1, w - 1), e = min(b + 1, h - 1), u = x - Float(a), q = y - Float(b)
            ;
            return (v[b * w + a] * (1 - u) + v[b * w + c] * u) * (1 - q) + (v[e * w + a] * (1 - u) + v[e * w + c] * u)
                * q
        }; return t
    }
    static func pgm(_ d: [UInt8]) throws -> Terrain {
        var p = 0;
        func tok() -> String {
            while p < d.count {
                if d[p] == 35 { while p < d.count, d[p] != 10 { p += 1 } } else if d[p] <= 32 { p += 1 } else { break }
            }; let a = p; while p < d.count, d[p] > 32 { p += 1 }; return String(decoding: d[a..<p], as: UTF8.self)
        }
        let k = tok();
        guard k == "P5" || k == "P2", let w = Int(tok()), let h = Int(tok()), let mx = Int(tok()), w > 1, h > 1,
            w <= 16384, h <= 16384, mx > 0, mx < 65536
        else { throw FormatError.damaged("bad PGM header") }; var v = [Float](); v.reserveCapacity(w * h)
        if k == "P2" {
            for _ in 0..<w * h {
                guard let x = Int(tok()) else { throw FormatError.damaged("too few heights") };
                v.append(Float(x) / Float(mx))
            }
        } else {
            p += 1; let b = mx > 255 ? 2 : 1;
            guard d.count - p >= w * h * b else { throw FormatError.damaged("too few heights") };
            for i in 0..<w * h {
                v.append(Float(b == 2 ? Int(d[p + i * 2]) << 8 | Int(d[p + i * 2 + 1]) : Int(d[p + i])) / Float(mx))
            }
        }
        return square(v, w, h)
    }
    /// USGS ASCII DEM: one 1024-byte header block, then one profile per column.
    static func dem(_ s: String) throws -> Terrain {
        let u = Array(s.utf8.filter { $0 != 10 && $0 != 13 });
        guard u.count > 2048 else { throw FormatError.damaged("too short for a DEM") };
        func num(_ a: ArraySlice<UInt8>) -> Double? {
            Double(
                String(decoding: a, as: UTF8.self).trimmingCharacters(in: .whitespaces).replacingOccurrences(
                    of: "D", with: "E"))
        }
        var p = 1024, cols: [[Float]] = [];
        while p + 144 <= u.count {
            guard let r = num(u[p + 12..<p + 18]).map({ Int($0) }), r > 0, r < 20000 else { break };
            var c = [Float](), q = p + 144, left = min(146, r);
            while c.count < r {
                for _ in 0..<left {
                    guard q + 6 <= u.count, let v = num(u[q..<q + 6]) else {
                        throw FormatError.damaged("bad elevation at byte \(q)")
                    }; c.append(Float(v)); q += 6
                }; p += 1024; q = p; left = min(170, r - c.count)
            }; cols.append(c)
        }
        guard cols.count > 1, let h = cols.map(\.count).max() else {
            throw FormatError.damaged("no elevation profiles")
        }; let lo = cols.joined().filter { $0 > -30000 }.min() ?? 0, w = cols.count;
        var v = [Float](repeating: 0, count: w * h);
        for x in 0..<w { for y in 0..<cols[x].count { v[(h - 1 - y) * w + x] = max(0, cols[x][y] - lo) } };
        let top = max(v.max() ?? 1, 1e-6); return square(v.map { $0 / top }, w, h)
    }
    public static func writeHeights(_ t: Terrain, _ url: URL) throws {
        switch url.pathExtension.lowercased() {
        case "pgm":
            var d = Data("P5\n\(t.n) \(t.n)\n65535\n".utf8);
            for v in t.h {
                let x = UInt16(max(0, min(1, v)) * 65535); d.append(UInt8(x >> 8)); d.append(UInt8(x & 255))
            }; try d.write(to: url, options: .atomic)
        case "png":
            let b = t.h.map { UInt16(max(0, min(1, $0)) * 65535) }.withUnsafeBytes { Data($0) };
            guard let p = CGDataProvider(data: b as CFData),
                let i = CGImage(
                    width: t.n, height: t.n, bitsPerComponent: 16, bitsPerPixel: 16, bytesPerRow: t.n * 2,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGBitmapInfo(
                        rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                    provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
                let o = encode(i, as: .png)
            else { throw FormatError.damaged("the image could not be encoded") }; try o.write(to: url, options: .atomic)
        case let e: throw FormatError.unsupported(e)
        }
    }
    public static func writeMesh(_ m: Mesh, _ url: URL) throws {
        var s = ""; func f(_ v: Float) -> String { String(format: "%.6g", v) }; let P = m.positions, T = m.triangles
        switch url.pathExtension.lowercased() {
        case "obj":
            s = "o \(url.deletingPathExtension().lastPathComponent)\n";
            for p in P { s += "v \(f(p.x)) \(f(p.y)) \(f(p.z))\n" };
            let uv = m.uvs.count == P.count, n = m.normals.count == P.count;
            if uv { for p in m.uvs { s += "vt \(f(p.x)) \(f(p.y))\n" } };
            if n { for p in m.normals { s += "vn \(f(p.x)) \(f(p.y)) \(f(p.z))\n" } }
            for t in stride(from: 0, to: T.count, by: 3) {
                s +=
                    "f"
                    + (0..<3).map {
                        let i = T[t + $0] + 1;
                        return " \(i)" + (uv || n ? "/\(uv ? "\(i)" : "")" + (n ? "/\(i)" : "") : "")
                    }.joined() + "\n"
            }
        case "stl":
            s = "solid talus\n";
            for t in stride(from: 0, to: T.count, by: 3) {
                let q = (0..<3).map { P[Int(T[t + $0])] }, c = cross(q[1] - q[0], q[2] - q[0]),
                    n = length(c) > 0 ? normalize(c) : V3(0, 1, 0)
                ;
                s +=
                    "facet normal \(f(n.x)) \(f(n.y)) \(f(n.z))\nouter loop\n"
                    + q.map { "vertex \(f($0.x)) \(f($0.y)) \(f($0.z))\n" }.joined() + "endloop\nendfacet\n"
            }; s += "endsolid talus\n"
        case "dxf":
            s = "0\nSECTION\n2\nENTITIES\n";
            for t in stride(from: 0, to: T.count, by: 3) {
                let q = [P[Int(T[t])], P[Int(T[t + 2])], P[Int(T[t + 1])]]; s += "0\n3DFACE\n8\nTALUS\n";
                for k in 0..<4 {
                    let p = q[min(k, 2)]; s += "\(10 + k)\n\(f(p.x))\n\(20 + k)\n\(f(p.z))\n\(30 + k)\n\(f(p.y))\n"
                }
            }; s += "0\nENDSEC\n0\nEOF\n"
        case "wrl":
            s =
                "#VRML V2.0 utf8\nShape { appearance Appearance { material Material { diffuseColor 0.7 0.7 0.7 } } geometry IndexedFaceSet { solid FALSE creaseAngle 1.0 coord Coordinate { point [\n"
                + P.map { "\(f($0.x)) \(f($0.y)) \(f($0.z))" }.joined(separator: ",\n") + "\n] } coordIndex [\n"
                + stride(from: 0, to: T.count, by: 3).map { "\(T[$0]), \(T[$0 + 1]), \(T[$0 + 2]), -1" }.joined(
                    separator: ",\n") + "\n] } }\n"
        case "usda":
            s =
                "#usda 1.0\n(\n    upAxis = \"Y\"\n)\ndef Mesh \"Talus\"\n{\n    int[] faceVertexCounts = [\(repeatElement("3", count: T.count / 3).joined(separator: ", "))]\n    int[] faceVertexIndices = [\(T.map(String.init).joined(separator: ", "))]\n    point3f[] points = [\(P.map { "(\(f($0.x)), \(f($0.y)), \(f($0.z)))" }.joined(separator: ", "))]\n    uniform token subdivisionScheme = \"none\"\n}\n"
        case let e: throw FormatError.unsupported(e)
        }
        try Data(s.utf8).write(to: url, options: .atomic)
    }
    /// One mesh for the given objects in world space. Booleans, lights and infinite planes have no triangles and are left out.
    public static func mesh(of ids: Set<UUID>, in s: Scene, terrainGrid: Int = 257, adaptive: Float = 0) -> Mesh {
        let w = s.worlds(), all = ids.reduce(into: Set<UUID>()) { $0.formUnion(s.descendants($1)) }; var out = Mesh();
        for o in s.objects where all.contains(o.id) && !o.hidden {
            let m =
                o.kind == .mesh
                ? o.mesh.flatMap { s.meshes[$0] }
                : o.kind == .terrain ? o.terrain?.mesh(grid: terrainGrid, error: adaptive) : Mesh.primitive(o);
            if let m, let x = w[o.id] { out.add(m, x) }
        }; out.computeNormals(); return out
    }
}
