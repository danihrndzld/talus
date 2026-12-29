import XCTest
import simd

@testable import TalusCore

/// Reads small files the way the app does: from disk, by extension.
final class ReaderTests: XCTestCase {
    private func file(_ ext: String, _ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try data.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    private func mesh(_ ext: String, _ data: Data) throws -> Mesh { try Formats.readMesh(file(ext, data)) }
    private func mesh(_ ext: String, _ text: String) throws -> Mesh { try mesh(ext, Data(text.utf8)) }

    // MARK: 3DS

    private func little(_ v: Int, _ bytes: Int) -> Data {
        Data((0..<bytes).map { UInt8(truncatingIfNeeded: v >> ($0 * 8)) })
    }
    private func chunk(_ id: Int, _ body: Data) -> Data { little(id, 2) + little(body.count + 6, 4) + body }
    private func floats3DS(_ v: [Float]) -> Data { v.reduce(Data()) { $0 + little(Int($1.bitPattern), 4) } }

    func testReads3DSAndTurnsItUpright() throws {
        let points = chunk(0x4110, little(3, 2) + floats3DS([0, 0, 0, 1, 0, 0, 0, 2, 5]))
        let faces = chunk(0x4120, little(1, 2) + [0, 1, 2, 0].reduce(Data()) { $0 + little($1, 2) })
        let object = chunk(0x4000, Data("Box\0".utf8) + chunk(0x4100, points + faces))
        // The second object proves that its indices start after the points of the first.
        let m = try mesh("3ds", chunk(0x4D4D, chunk(0x3D3D, object + object)))
        XCTAssertEqual(m.positions.count, 6)
        XCTAssertEqual(m.positions[2], V3(0, 5, 2), "3DS has Z up, Talus has Y up")
        XCTAssertEqual(m.triangles, [0, 2, 1, 3, 5, 4])
    }
    func testRefusesDeeplyNested3DS() {
        let depth = 200_000
        var d = Data(capacity: depth * 6)
        for i in 0..<depth { d += little(0x4D4D, 2) + little((depth - i) * 6, 4) }
        XCTAssertThrowsError(try mesh("3ds", d))
    }

    // MARK: DXF

    private func dxf(_ pairs: [(Int, String)]) -> String { pairs.map { "\($0.0)\n\($0.1)\n" }.joined() + "0\nEOF\n" }
    private func vertex(_ x: Int, _ y: Int, _ z: Int, flags: Int = 0) -> [(Int, String)] {
        [(0, "VERTEX"), (10, "\(x)"), (20, "\(y)"), (30, "\(z)"), (70, "\(flags)")]
    }

    func testReadsDXFGrid() throws {
        var p: [(Int, String)] = [(0, "POLYLINE"), (70, "16"), (71, "2"), (72, "3")]
        for i in 0..<2 { for j in 0..<3 { p += vertex(i, j, 7) } }
        let m = try mesh("dxf", dxf(p + [(0, "SEQEND")]))
        XCTAssertEqual(m.positions.count, 6)
        XCTAssertEqual(m.triangles.count, 2 * 2 * 3)
        XCTAssertTrue(m.positions.allSatisfy { $0.y == 7 }, "DXF has Z up, Talus has Y up")
    }
    func testReadsDXFPolyface() throws {
        var p: [(Int, String)] = [(0, "POLYLINE"), (70, "64")]
        for (x, y) in [(0, 0), (1, 0), (1, 1), (0, 1)] { p += vertex(x, y, 0, flags: 192) }
        p += [(0, "VERTEX"), (70, "128"), (71, "1"), (72, "2"), (73, "-3"), (74, "4"), (0, "SEQEND")]
        let m = try mesh("dxf", dxf(p))
        XCTAssertEqual(m.positions.count, 4)
        XCTAssertEqual(m.triangles.count, 6)
    }
    func testRefusesAFileThatIsNotAMesh() {
        XCTAssertThrowsError(try mesh("3ds", "junk"))
        XCTAssertThrowsError(try mesh("doc", "junk"))
    }
    func testRefusesHugeDXFIndices() {
        let p: [(Int, String)] = [(0, "POLYLINE"), (70, "16"), (71, "1e25"), (72, "1e25")]
        XCTAssertThrowsError(try mesh("dxf", dxf(p + [(0, "SEQEND")])))
        let q: [(Int, String)] = [(0, "VERTEX"), (70, "128"), (71, "1e25"), (72, "-9223372036854775808"), (73, "3")]
        XCTAssertThrowsError(try mesh("dxf", dxf(q)))
    }

    // MARK: LightWave

    private func big(_ v: Int, _ bytes: Int) -> Data { Data(little(v, bytes).reversed()) }
    private func iff(_ id: String, _ body: Data) -> Data {
        Data(id.utf8) + big(body.count, 4) + body + Data(count: body.count % 2)
    }
    private var square: Data {
        [Float](arrayLiteral: 0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 1, 0).reduce(Data()) { $0 + big(Int($1.bitPattern), 4) }
    }

    func testReadsLightWave5() throws {
        let polygon = [4, 0, 1, 2, 3, 1].reduce(Data()) { $0 + big($1, 2) }
        let m = try mesh("lwo", iff("FORM", Data("LWOB".utf8) + iff("PNTS", square) + iff("POLS", polygon + polygon)))
        XCTAssertEqual(m.positions.count, 4)
        XCTAssertEqual(m.triangles, [0, 1, 2, 0, 2, 3, 0, 1, 2, 0, 2, 3])
        XCTAssertEqual(m.positions, [V3(0, 0, 0), V3(1, 0, 0), V3(1, 1, 0), V3(0, 1, 0)])
    }
    /// A negative surface is followed by a count of detail polygons, and 0x7FFF is the last positive one.
    func testReadsLightWave5DetailPolygons() throws {
        let polygons = [3, 0, 1, 2, 0xFFFF, 0, 3, 1, 2, 3, 0x7FFF, 3, 0, 2, 3, 1].reduce(Data()) { $0 + big($1, 2) }
        let m = try mesh("lwo", iff("FORM", Data("LWOB".utf8) + iff("PNTS", square) + iff("POLS", polygons)))
        XCTAssertEqual(m.triangles, [0, 1, 2, 1, 2, 3, 0, 2, 3])
    }
    func testReadsLightWave6WithLongIndicesAndSkipsCurves() throws {
        let polygon = big(3, 2) + big(0, 2) + big(1, 2) + big(0xFF00_0002, 4)
        let layer =
            iff("PNTS", square) + iff("POLS", Data("CURV".utf8) + polygon) + iff("POLS", Data("FACE".utf8) + polygon)
        let m = try mesh("lwo", iff("FORM", Data("LWO2".utf8) + layer + layer))
        XCTAssertEqual(m.positions.count, 8)
        XCTAssertEqual(m.triangles, [0, 1, 2, 4, 5, 6], "indices count from the first point of their layer")
    }

    // MARK: VRML

    func testReadsVRMLWithoutAFinalMarker() throws {
        let set = "Coordinate { point [0 0 0, 1 0 0, 1 1 0, 0 1 0] } # a note [\ncoordIndex [0, 1, 2, 3]\n"
        let m = try mesh("wrl", "#VRML V2.0 utf8\n" + set + set)
        XCTAssertEqual(m.triangles, [0, 1, 2, 0, 2, 3, 4, 5, 6, 4, 6, 7])
    }

    func testRefusesHugeVRMLIndices() {
        for index in ["1e30", "nan", "inf", "4294967295"] {
            let s = "#VRML V2.0 utf8\nCoordinate { point [0 0 0, 1 0 0, 0 1 0] } coordIndex [0, 1, \(index), -1]"
            XCTAssertThrowsError(try mesh("wrl", s), index)
        }
    }

    // MARK: Heights

    /// A DEM of the given columns, each listed from south to north.
    private func dem(_ columns: [[Int]], rows: String? = nil) -> Data {
        func pad(_ s: String, _ n: Int) -> String { String(repeating: " ", count: max(0, n - s.count)) + s }
        var s = String(repeating: " ", count: 1024)
        for c in columns {
            let head = pad("", 12) + pad(rows ?? "\(c.count)", 6) + pad("", 126)
            let body = head + c.map { pad("\($0)", 6) }.joined()
            s += body + String(repeating: " ", count: 1024 - body.count)
        }
        return Data(s.utf8)
    }
    func testReadsDEMWithNorthAtTheTop() throws {
        let t = try Formats.readHeights(file("dem", dem([[100, 100, 300], [100, 100, 100], [100, 100, 100]])))
        XCTAssertEqual(t.h[0], 1, accuracy: 1e-4, "the highest point is in the north-west corner")
        XCTAssertEqual(t.h[t.h.count - 1], 0, accuracy: 1e-4)
    }
    func testRefusesBadDEM() throws {
        for rows in ["1D+300", "inf", "nan", "-5"] {
            XCTAssertThrowsError(try Formats.readHeights(file("dem", dem([[1, 2], [3, 4]], rows: rows))), rows)
        }
    }
    func testReadsTextPGM() throws {
        let t = try Formats.readHeights(file("pgm", Data("P2\n# note\n2 2\n10\n0 10 5 0\n".utf8)))
        XCTAssertEqual(t.h[t.n - 1], 1, accuracy: 1e-4)
        XCTAssertEqual(t.h[t.n * (t.n - 1)], 0.5, accuracy: 1e-4)
    }
    func testReadsBytePGM() throws {
        let t = try Formats.readHeights(file("pgm", Data("P5 2 2 255\n".utf8) + Data([0, 255, 51, 0])))
        XCTAssertEqual(t.h[t.n - 1], 1, accuracy: 1e-4)
        XCTAssertEqual(t.h[t.n * (t.n - 1)], 0.2, accuracy: 1e-4)
    }
    /// A download that stopped early may fail to open, but it must never stop the app.
    func testFilesThatEndEarlyNeverCrash() throws {
        let face = [0, 1, 2, 0].reduce(little(1, 2)) { $0 + little($1, 2) }
        let points = chunk(0x4110, little(1, 2) + floats3DS([1, 2, 3]))
        let polygon = iff("POLS", Data("FACE".utf8) + big(3, 2) + big(0, 2) + big(1, 2) + big(0xFF00_0002, 4))
        let whole = [
            "3ds": chunk(0x4D4D, chunk(0x4000, Data("Box\0".utf8) + points + chunk(0x4120, face))),
            "lwo": iff("FORM", Data("LWO2".utf8) + iff("PNTS", square) + polygon),
            "pgm": Data("P5 2 2 65535\n".utf8) + Data(count: 8),
        ]
        for (ext, data) in whole {
            for n in 0..<data.count {
                let url = try file(ext, data.prefix(n))
                _ = ext == "pgm" ? nil : try? Formats.readMesh(url)
                _ = ext == "pgm" ? try? Formats.readHeights(url) : nil
            }
        }
        let heights = dem([Array(repeating: 1, count: 146), Array(repeating: 2, count: 146)])
        for n in heights.count - 40..<heights.count { _ = try? Formats.readHeights(file("dem", heights.prefix(n))) }
    }
    func testHeightFilesKeepEveryStep() throws {
        let t = Terrain(n: 256, h: (0..<65536).map { Float($0) / 65535 })
        for ext in Formats.heightOut {
            let url = try file(ext, Data())
            try Formats.writeHeights(t, url)
            let r = try Formats.readHeights(url, size: 256)
            let worst = zip(t.h, r.h).map { abs($0 - $1) }.max()!
            XCTAssertLessThan(worst, 0.4 / 65535, ext)
        }
    }

    // MARK: Export

    func testEveryMeshFormatKeepsTheShape() throws {
        var ring = Object(.torus)
        ring.torusRadius = 0.4
        let m = Mesh.primitive(ring, detail: 16)!
        for ext in Formats.meshOut {
            let url = try file(ext, Data())
            try Formats.writeMesh(m, url)
            let r = try Formats.readMesh(url)
            XCTAssertEqual(r.triangles.count, m.triangles.count, ext)
            let top = r.positions.reduce(V3(repeating: -9), simd_max)
            XCTAssertLessThan(length(top - V3(0.5, 0.2, 0.5)), 1e-3, ext)
        }
    }

    func testExportJoinsWhatIsVisibleInWorldSpace() {
        var scene = Scene(), hidden = Object(.cube, "hidden"), light = Object(.light, "light")
        hidden.hidden = true
        light.xf.pos = V3(500, 0, 0)
        let left = Object(.cube, "left", Xform(pos: V3(-10, 0, 0), scale: V3(2, 2, 2)))
        let right = Object(.cube, "right", Xform(pos: V3(10, 0, 0), scale: V3(2, 2, 2)))
        scene.objects = [left, right, hidden, light]
        let group = scene.group(Set(scene.objects.map(\.id)))!
        let m = Formats.mesh(of: [group], in: scene), x = m.positions.map(\.x)
        XCTAssertEqual(m.triangles.count, 2 * 12 * 3, "the hidden cube and the light are left out")
        XCTAssertEqual(x.min()!, -11, accuracy: 1e-3)
        XCTAssertEqual(x.max()!, 11, accuracy: 1e-3)
    }
}
