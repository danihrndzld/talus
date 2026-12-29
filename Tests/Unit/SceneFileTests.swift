import XCTest

@testable import TalusCore

final class SceneFileTests: XCTestCase {
    private func link(_ o: Object, in parent: Object) -> Object {
        var o = o
        o.parent = parent.id
        return o
    }
    private func reopened(_ objects: [Object]) throws -> Scene {
        var s = Scene()
        s.objects = objects
        return try Scene.load(s.data())
    }

    func testAnOpenedSceneIsTheSavedScene() throws {
        var sut = Scene.starter(), stone = Object(.mesh), lamp = Object(.light)
        stone.mesh = UUID()
        lamp.light = Light(.spot)
        sut.meshes[stone.mesh!] = .stone(seed: 1)
        sut.objects += [stone, lamp]
        sut.pictures = [Picture(name: "p", png: Data([1, 2, 3]))]
        sut.savedCameras[2] = CameraValues()
        sut.key(.transform, stone.id, at: 1)
        sut.key(.sky, nil, at: 1)
        XCTAssertEqual(try Scene.load(sut.data()), sut)
    }
    /// Heights are stored in 16 bits, so the first save rounds them; later saves must change nothing.
    func testSavingLandAgainChangesNothing() throws {
        var land = Object(.terrain)
        land.terrain = Terrain(n: 2, h: [0, 0.1234567, 0.5, 1])
        let first = try reopened([land])
        XCTAssertEqual(try Scene.load(first.data()), first)
        assertNear(first.objects[0].terrain!.h, [0, 0.12346, 0.5, 1])
    }
    /// The renderer never draws less than 1° or more than 175°, and a field of 0° has no focal length.
    func testAFieldOfViewThatNoCameraHasIsLimited() throws {
        var s = Scene()
        s.camera.v.fov = 0
        s.savedCameras[1] = s.camera.v
        s.savedCameras[1]!.fov = 500
        let sut = try Scene.load(s.data())
        XCTAssertEqual([sut.camera.v.fov, sut.savedCameras[1]?.fov], [1, 175])
    }
    func testOtherFilesAreRefused() {
        XCTAssertThrowsError(try Scene.load(Data("{}".utf8)))
        XCTAssertThrowsError(try Scene.load(Data("not a scene".utf8)))
    }
    func testAMeshWithAPointAtInfinityIsRefused() throws {
        var s = Scene(), m = Mesh.primitive(Object(.cube))!
        m.positions[0].x = .nan
        s.meshes[UUID()] = m
        let file = try s.data()
        XCTAssertThrowsError(try Scene.load(file))
    }
    func testOnlyTheLinkThatClosesALoopIsCut() throws {
        let a = Object(.group), b = link(Object(.group), in: a)
        let sut = try reopened([link(a, in: b), b])
        XCTAssertEqual(sut.objects.map(\.parent), [nil, a.id])
    }
    func testAnObjectInsideItselfComesOut() throws {
        let a = Object(.group)
        XCTAssertEqual(try reopened([link(a, in: a)]).objects.map(\.parent), [nil])
    }
    func testAMissingParentIsForgotten() throws {
        XCTAssertEqual(try reopened([link(Object(.cube), in: Object(.group))]).objects.map(\.parent), [nil])
    }
    func testARepeatedIDIsReplaced() throws {
        let a = Object(.cube), sut = try reopened([a, a])
        XCTAssertEqual(sut.objects[0].id, a.id)
        XCTAssertNotEqual(sut.objects[1].id, a.id)
    }
    func testEndlessNestingIsCutSoThatBoundsReturn() throws {
        let chain = (0..<3000).reduce(into: [Object(.group)]) { list, _ in
            list.append(link(Object(.group), in: list.last!))
        }
        let sut = try reopened(chain)
        _ = sut.bounds(sut.objects[0], sut.worlds())
        XCTAssertEqual(sut.objects.count, 3001)
    }
    func testTwoFilesCannotCloseALoopTogether() throws {
        let a = Object(.group), b = Object(.group)
        var sut = try reopened([link(a, in: b)])
        try sut.merge(reopened([link(b, in: a)]))
        XCTAssertEqual(sut.objects.map(\.parent), [nil, nil])
    }
}
final class InflateTests: XCTestCase {
    private let mega = 1 << 20
    /// 8 MB of zeros in a few bytes.
    private func bomb() throws -> Data { try (Data(count: 8 * mega) as NSData).compressed(using: .lzfse) as Data }

    func testDataThatFitsIsReadWhole() throws {
        XCTAssertEqual(try inflate(bomb(), limit: 8 * mega, nil).count, 8 * mega)
    }
    func testDataThatGrowsPastItsLimitIsRefused() throws {
        let data = try bomb()
        XCTAssertThrowsError(try inflate(data, limit: 8 * mega - 1, nil))
    }
    func testOneBudgetCoversTheWholeFile() throws {
        let data = try bomb(), budget = Budget()
        budget.left = 12 * mega
        XCTAssertNoThrow(try inflate(data, budget))
        XCTAssertThrowsError(try inflate(data, budget))
    }
    func testNoDataStaysEmpty() throws { XCTAssertEqual(try inflate(Data(), nil), Data()) }
}
