import XCTest
import simd

@testable import TalusCore

/// Builds small Bryce 4 files, since the repository cannot hold real ones.
struct LegacyFile {
    let isBig: Bool
    private(set) var data = Data("CCmF".utf8) + Data(count: 0x290 - 4)

    /// Adds a record. `write` receives its bytes, and offsets count from its start.
    mutating func add(size: Int, _ write: (inout Record) -> Void) {
        var r = Record(isBig: isBig, data: Data(count: size + 12))
        write(&r)
        let sizes = Record(isBig: true, data: Data(count: 8)).with {
            $0.put(size + 12, 0); $0.put(size, 4)
        }
        r.data.replaceSubrange(0..<8, with: sizes.data)
        data += r.data
    }
    mutating func addObject(
        _ name: String, at p: V3 = .zero, size: Int = 640, _ more: (inout Record) -> Void = { _ in }
    ) {
        add(size: size) {
            $0.put(1, 0x10)
            $0.put(Data(name.utf8), 0x14)
            $0.put(1, 0x114)
            for m in [0x128, 0x188] {
                for axis in 0..<3 { $0.put(1.0, m + axis * 32) }
                for axis in 0..<3 { $0.put(Double(p[axis]), m + 72 + axis * 8) }
            }
            more(&$0)
        }
    }
    mutating func addChildren(_ list: [(String, String)]) {
        add(size: 12 + 16 * list.count) {
            $0.put(1, 12)
            $0.put(list.count, 20)
            for (i, c) in list.enumerated() { $0.put(tag: c.0, 24 + i * 16); $0.put(tag: c.1, 28 + i * 16) }
        }
    }

    struct Record {
        let isBig: Bool
        var data: Data

        func with(_ f: (inout Record) -> Void) -> Record { var r = self; f(&r); return r }
        mutating func put(_ d: Data, _ at: Int) { data.replaceSubrange(at..<at + d.count, with: d) }
        mutating func put(_ v: Int, _ at: Int) { putBytes(of: UInt32(v).bigEndian, at) }
        mutating func put(_ v: Double, _ at: Int) { putBytes(of: v.bitPattern.bigEndian, at) }
        mutating func put(tag: String, _ at: Int) { put(ordered(Data(tag.utf8)), at) }
        private mutating func putBytes<T>(of v: T, _ at: Int) { put(ordered(withUnsafeBytes(of: v) { Data($0) }), at) }
        private func ordered(_ d: Data) -> Data { isBig ? d : Data(d.reversed()) }
    }
}

final class LegacyFileTests: XCTestCase {
    /// A group with a cone and a sphere, a mesh and a terrain.
    private func sample(isBig: Bool) -> Data {
        var f = LegacyFile(isBig: isBig)
        f.addObject("Group 1", at: V3(1, 0, 0))
        f.addObject("Thing", at: V3(0, 2, 0)) { $0.put(0x10, 0x11c) }
        f.addObject("Sphere 1")
        f.addChildren([("3dob", "cone"), ("3dob", "sphr")])
        f.addObject("Rock", size: 860 + 24 * 3 + 76) {
            $0.put(3, 0x290)
            $0.put(1, 0x298)
            for (i, v) in [0.0, 0, 0, 4, 0, 0, 0, 2, 0].enumerated() { $0.put(v, 12 + 860 + i * 8) }
            for i in 0..<3 { $0.put(i, 12 + 860 + 72 + i * 4) }
        }
        f.addObject("Land", size: 912) {
            $0.put(16, 0x2ec)
            $0.put(tag: "rle_", 0x2f4)
            $0.put(8, 0x2f8)
            $0.put(Data([0, 128, 0, 0, 0, 128, 255, 255]), 0x390)
        }
        return f.data
    }

    func testImportsEveryShapeInBothByteOrders() throws {
        for isBig in [true, false] {
            let s = try LegacyImport(sample(isBig: isBig)).scene, order = isBig ? "big" : "little"
            XCTAssertEqual(s.objects.map(\.kind), [.group, .cone, .sphere, .mesh, .terrain], order)
            let (group, cone, rock, land) = (s.objects[0], s.objects[1], s.objects[3], s.objects[4])
            XCTAssertEqual(s.objects.map(\.parent), [nil, group.id, group.id, nil, nil], order)
            XCTAssertEqual(cone.boolean, .negative)
            XCTAssertEqual(s.worlds()[cone.id]!.point(.zero), V3(10, 20, 0), "one file unit is 10 Talus units")
            XCTAssertEqual(rock.xf.pos, V3(20, 10, 0), "a mesh moves to the middle of its points")
            XCTAssertEqual(s.meshes[rock.mesh!]!.triangles, [0, 2, 1])
            XCTAssertEqual(land.terrain!.h.first, 0)
            XCTAssertEqual(land.terrain!.h.last, 1)
        }
    }
    func testReadsSizesNormalsAndLattices() throws {
        var f = LegacyFile(isBig: true)
        f.addObject("Cube 1") { $0.put(3.0, 0x188 + 64) }
        f.addObject("Path 1")
        // Two points for normals, one texture coordinate and two faces.
        f.addObject("Rock", size: 860 + 24 * 6 + 8 + 76 * 2) {
            for (at, count) in [(0x290, 4), (0x294, 2), (0x298, 2), (0x29c, 1)] { $0.put(count, at) }
            for (i, v) in [0.0, 0, 0, 1, 0, 0, 1, 1, 0, 0, 1, 1].enumerated() { $0.put(v, 12 + 860 + i * 8) }
            for (i, v) in [0, 1, 2].enumerated() { $0.put(v, 12 + 860 + 152 + i * 4) }
            for (i, v) in [0, 2, 3].enumerated() { $0.put(v, 12 + 860 + 152 + 76 + i * 4) }
        }
        f.addObject("Land", size: 900 + 512) { $0.put(16, 0x2ec) }
        f.addChildren([("3dob", "symh"), ("camr", "camr")])
        let s = try LegacyImport(f.data).scene
        XCTAssertEqual(s.objects.map(\.kind), [.cube, .path, .mesh, .terrain])
        XCTAssertEqual(s.objects[0].xf.scale, V3(20, 20, 60), "Bryce shapes are two units wide")
        XCTAssertEqual(s.objects[1].xf.scale, V3(10, 10, 10), "the points of a path keep their size")
        XCTAssertEqual(s.meshes[s.objects[2].mesh!]!.triangles, [0, 2, 1, 0, 3, 2])
        XCTAssertTrue(s.objects[3].terrain!.lattice)
        XCTAssertNil(s.objects[3].parent, "a list with a camera is the whole scene, not a group")
    }
    func testReadsPathsAndPlainHeights() throws {
        var f = LegacyFile(isBig: true)
        f.addObject("Path 1", size: 704 + 100 * 3) {
            $0.put(3, 0x294)
            for i in 0..<3 { $0.put(Double(i), 0x2cc + i * 100) }
        }
        f.addObject("Ramp", size: 900 + 512) {
            $0.put(16, 0x2ec)
            for i in 0..<256 { $0.put(Data([UInt8(i), UInt8(i)]), 0x390 + i * 2) }
        }
        // The last run is longer than the terrain.
        f.addObject("Flat", size: 912) {
            $0.put(16, 0x2ec)
            $0.put(tag: "rle_", 0x2f4)
            $0.put(8, 0x2f8)
            $0.put(Data([0, 200, 0, 0, 1, 0, 255, 255]), 0x390)
        }
        let o = try LegacyImport(f.data).scene.objects
        XCTAssertEqual(o.map(\.kind), [.path, .terrain, .terrain])
        XCTAssertEqual(o[0].points, [V3(0, 0, 0), V3(1, 0, 0), V3(2, 0, 0)])
        XCTAssertEqual(o[1].terrain!.h, (0..<256).map { Float($0) / 255 })
        XCTAssertEqual(o[2].terrain!.h.filter { $0 == 1 }.count, 56)
    }
    func testSkipsATerrainWithMissingHeights() throws {
        var f = LegacyFile(isBig: true)
        f.addObject("Cube 1")
        f.addObject("Land", size: 900 + 300) { $0.put(16, 0x2ec) }
        let i = try LegacyImport(f.data)
        XCTAssertEqual(i.scene.objects.map(\.kind), [.cube])
        XCTAssertTrue(i.notes.contains { $0.hasPrefix("1 objects could not be read") })
    }
    func testNamesShapesByTheirDefaultNames() throws {
        var f = LegacyFile(isBig: true)
        let expected: [(String, Kind)] = [
            ("Brick 1", .cube), ("Ellipsoid 2", .sphere), ("Water Plane", .plane), ("Torus 1", .torus),
            ("Radial Light", .cube), ("Disc 1", .disc), ("Picture 1", .square), ("Path 1", .path),
        ]
        for (name, _) in expected { f.addObject(name) }
        XCTAssertEqual(try LegacyImport(f.data).scene.objects.map(\.kind), expected.map(\.1))
    }
    func testReadsTheCameraAndTheSun() throws {
        var f = LegacyFile(isBig: false)
        f.addObject("Cube 1")
        f.addObject("sunlight", size: 1000) { $0.put(1.0, 0x370) }
        f.add(size: 808) {
            $0.put(1, 0x10)
            $0.put(Data("perspective".utf8), 0x14)
            $0.put(1.0, 0x1a8)
            $0.put(1.0, 0x1b8)
            $0.put(3.0, 0x1d0)
            $0.put(Double.pi / 4, 0x2e0)
        }
        let s = try LegacyImport(f.data).scene
        XCTAssertEqual(s.sky.v.altitude, 90, accuracy: 0.01)
        XCTAssertEqual(s.camera.v.pos, V3(30, 0, 0))
        XCTAssertEqual(s.camera.v.yaw, 90, accuracy: 0.01)
        XCTAssertEqual(s.camera.v.fov, 45, accuracy: 0.01)
    }
    /// A material record comes before its object, and the colours of its texture come before the material.
    private func fileWithMaterial(texture: Bool, _ more: (inout LegacyFile.Record) -> Void = { _ in }) -> Data {
        var f = LegacyFile(isBig: true)
        if texture {
            f.add(size: 1588) {
                $0.put(1, 0x10)
                for (i, c) in [0xFF0000, 0x00FF00, 0x0000FF].enumerated() { $0.put(c, 0x248 + i * 4) }
            }
        }
        f.add(size: 976) {
            $0.put(1, 0x10)
            $0.put(Data("Gold".utf8), 0x14)
            $0.put(7, 0x134)
            for (at, v) in [(0x138, 1.0), (0x13c, 0.5), (0x250, 0.75), (0x2f0, 9), (0x380, 1.5)] as [(Int, Float)] {
                $0.put(Int(v.bitPattern), at)
            }
            more(&$0)
        }
        f.addObject("Cube 1")
        f.addObject("Cube 2")
        return f.data
    }
    func testAMaterialBelongsToTheNextObject() throws {
        let o = try LegacyImport(fileWithMaterial(texture: false)).scene.objects
        XCTAssertEqual(o.map(\.material.name), ["Gold", "Imported"])
        XCTAssertEqual(o[0].material.v.diffuseColor, V3(1, 0.5, 0))
        XCTAssertEqual(o[0].material.v.diffusion, 0.75)
        XCTAssertEqual(o[0].material.v.reflection, 1, "a share cannot be more than all")
        XCTAssertEqual(o[0].material.v.refraction, 1.5)
        XCTAssertNil(o[0].material.slots[0])
    }
    func testImpossibleRefractionBecomesNone() throws {
        let data = fileWithMaterial(texture: false) { $0.put(Int(Float(40).bitPattern), 0x380) }
        XCTAssertEqual(try LegacyImport(data).scene.objects[0].material.v.refraction, 1)
    }
    func testATextureKeepsItsColours() throws {
        let i = try LegacyImport(fileWithMaterial(texture: true)), m = i.scene.objects[0].material
        XCTAssertEqual(m.slots[0]?.texture.components[0].colors, [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)])
        XCTAssertEqual(m.sources[Channel.diffuseColor.rawValue], 1)
        XCTAssertEqual(m.sources[Channel.bump.rawValue], 0, "this material has no bump")
        XCTAssertFalse(i.notes.isEmpty, "the user learns that the texture is not exact")
    }
    func testALibraryNameReplacesTheNameOfItsObject() throws {
        var f = LegacyFile(isBig: true)
        f.addObject("Cube 1")
        f.add(size: 321) { $0.put(Data("Old Barn".utf8), 12) }
        XCTAssertEqual(try LegacyImport(f.data).scene.objects.map(\.name), ["Old Barn"])
    }
    func testOtherFilesAreRefused() {
        XCTAssertThrowsError(try LegacyImport(Data("CCmF".utf8)))
        XCTAssertThrowsError(try LegacyImport(Data(count: 5000)))
    }
    /// Any bytes at all may fail to import, but they must never stop the app.
    func testDamagedFilesNeverCrash() {
        var random = SplitMix(9)
        let good = [sample(isBig: true), sample(isBig: false)]
        for _ in 0..<3000 {
            var d = good.randomElement(using: &random)!
            for _ in 0..<Int.random(in: 1...30, using: &random) {
                d[Int.random(in: 0x290..<d.count, using: &random)] = [0, 1, 127, 128, 255].randomElement(
                    using: &random)!
            }
            _ = try? LegacyImport(d)
        }
    }
}
