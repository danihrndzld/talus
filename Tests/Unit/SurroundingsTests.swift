import XCTest
import simd

@testable import TalusCore

final class SurroundingsTests: XCTestCase {
    private var scene = Scene()

    override func setUp() { scene = Scene() }

    @discardableResult private func add(_ k: Kind, _ pos: V3, _ size: V3 = V3(10, 10, 10), rot: V3 = .zero) -> UUID {
        let o = Object(k, "\(k.rawValue) \(scene.objects.count)", Xform(pos: pos, rot: rot, scale: size))
        scene.objects.append(o)
        return o.id
    }
    /// How far a cube of 10 at a height of 30 goes to each place along an axis.
    private func places(_ axis: Int = 1, at p: V3 = V3(0, 30, 0), moved: V3 = .zero) -> [Float] {
        let id = add(.cube, p)
        defer { scene.objects.removeLast() }
        return Surroundings(scene, moving: [id]).contacts(axis, moved: moved).map(\.at).sorted()
    }

    func testWithoutAPlaneTheGroundIsAtZero() {
        assertNear(places(), [-25])
    }
    func testTheLowestLevelPlaneIsTheGroundAndTheOthersAreWater() {
        add(.plane, V3(0, -3, 0), V3(1, 1, 1))
        add(.plane, V3(0, 5, 0), V3(1, 1, 1))
        let id = add(.cube, V3(0, 30, 0))
        let all = Surroundings(scene, moving: [id]).contacts(1, moved: .zero)
        XCTAssertEqual(all.first { $0.stops }?.at, -28)
        XCTAssertEqual(all.first { !$0.stops }?.at, -20)
    }
    func testATiltedPlaneIsNotGround() {
        add(.plane, V3(0, 8, 0), V3(1, 1, 1), rot: V3(20, 0, 0))
        assertNear(places(), [-25])
    }
    func testAHiddenPlaneIsNotGround() {
        add(.plane, V3(0, 8, 0), V3(1, 1, 1))
        scene.objects[0].hidden = true
        assertNear(places(), [-25])
    }

    /// Two by two heights: 0 and 1 along x at the front, 1 and 1 at the back. The land is 100 wide and 40 high, around 20.
    private func addLand(_ change: (inout Terrain) -> Void = { _ in }) {
        let id = add(.terrain, V3(0, 20, 0), V3(100, 40, 100))
        var t = Terrain(n: 2, h: [0, 1, 1, 1])
        change(&t)
        scene[id]?.terrain = t
    }
    func testLandStopsItWhereItsTriangleIs() {
        addLand()
        // the middle lies on the edge between the triangles, which goes from 1 to 1
        assertNear(places(), [15])
    }
    func testLandIsReadUnderThePlaceItMovesTo() {
        addLand()
        // a quarter of the way along both sides: 0 + 1/4 + 1/4 of 40
        assertNear(places(moved: V3(-25, 0, -25)), [-5])
        // the other triangle is level at the top
        assertNear(places(moved: V3(25, 0, 25)), [15])
    }
    func testOutsideTheLandTheGroundCounts() {
        addLand()
        assertNear(places(moved: V3(80, 0, 0)), [-25])
    }
    func testAHoleInTheLandLeadsToTheGround() {
        addLand { $0.clipHigh = 0.9 }
        assertNear(places(), [-25])
    }
    func testAMirroredLandIsHalfAsHighFromItsMiddle() {
        addLand { $0.lattice = true }
        // 20 + 1/2 of 40
        assertNear(places(), [15])
        assertNear(places(moved: V3(-25, 0, -25)), [5])
    }

    func testLandDoesNotStopOtherLand() {
        addLand()
        let id = add(.terrain, V3(0, 60, 0), V3(100, 40, 100))
        assertNear(Surroundings(scene, moving: [id]).contacts(1, moved: .zero).map(\.at), [-40])
    }

    func testTheTopOfACubeHoldsWhatIsOverIt() {
        add(.cube, V3(0, 5, 0))
        // its top is at 10 and its bottom at 0, where the top of the moving one can meet it
        assertNear(places(), [-35, -25, -15])
    }
    func testTheTopOfACubeBesideItDoesNot() {
        add(.cube, V3(30, 5, 0))
        assertNear(places(), [-25])
    }
    func testADiscHoldsOnItsTop() {
        add(.disc, V3(0, 12, 0))
        assertNear(places(), [-25, -13])
    }
    func testSidesMeetWhenTheBoxesFaceEachOther() {
        add(.cube, V3(40, 30, 0))
        assertNear(places(0), [30, 50])
        assertNear(places(2), [])
    }
    func testATurnedCubeHasNoSides() {
        add(.cube, V3(40, 30, 0), rot: V3(0, 30, 0))
        assertNear(places(0), [])
    }
    func testASpherePresentsNoSides() {
        add(.sphere, V3(40, 30, 0))
        assertNear(places(0), [])
    }
    func testACutterIsNotThere() {
        add(.cube, V3(40, 30, 0))
        scene.objects[0].boolean = .negative
        assertNear(places(0), [])
    }
    func testItDoesNotTouchItsOwnParts() {
        let a = add(.cube, V3(0, 30, 0)), b = add(.cube, V3(0, 40, 0))
        scene[b]?.parent = a
        XCTAssertEqual(Surroundings(scene, moving: [a]).contacts(1, moved: .zero).map(\.at), [-25])
    }
    func testLightsAndPlanesTouchNothing() {
        let light = add(.light, V3(0, 30, 0)), plane = add(.plane, V3(0, 5, 0), V3(1, 1, 1))
        for id in [light, plane] {
            XCTAssertTrue(Surroundings(scene, moving: [id]).contacts(1, moved: .zero).isEmpty)
        }
    }
    func testItSaysWhatItTouches() {
        addLand()
        add(.cube, V3(0, 60, 0))
        let id = add(.cube, V3(0, 100, 0)), s = Surroundings(scene, moving: [id])
        XCTAssertEqual(
            s.contacts(1, moved: .zero).sorted { $0.at < $1.at }.map { s.words($0.id, moved: .zero) },
            ["On terrain 0", "Touching cube 1", "Touching cube 1"])
        XCTAssertEqual(s.words("floor", moved: V3(200, 0, 0)), "On the ground")
    }

    // MARK: in the hand
    /// Slides a cube of 10 from beside the land over it. One point is 0.1 units.
    private func slide(from p: V3, to: [V3]) -> [Float] {
        let id = add(.cube, p)
        defer { scene.objects.removeLast() }
        var h = Hand(scene, moving: [id])
        return to.map {
            h.move($0, along: [0, 1, 2], point: V3(repeating: 0.1), level: true)
            return h.at.y
        }
    }
    func testWhatRestsOnTheGroundFollowsTheLand() {
        addLand()
        // the land is 40 high in the middle
        assertNear(slide(from: V3(-80, 5, 0), to: [V3(80, 0, 0), V3(0, 0, 0)]), [40, 0])
    }
    func testAHillLiftsWhatFloatsAndSetsItBack() {
        addLand()
        // its base is at 25; the land is 40, then 0.75 · 40 = 30, then 0.5 · 40 = 20
        let to = [V3(80, 0, 0), V3(55, 0, 0), V3(55, 0, -25)]
        assertNear(slide(from: V3(-80, 30, 0), to: to), [15, 5, 0])
    }
    func testWhatIsBuriedStaysBuried() {
        addLand()
        assertNear(slide(from: V3(0, 5, 0), to: [V3(-25, 0, -25)]), [0])
    }
    func testABoatPassesAnIslandAndStaysOnTheWater() {
        addLand()
        add(.plane, .zero, V3(1, 1, 1))
        add(.plane, V3(0, 10, 0), V3(1, 1, 1))
        assertNear(slide(from: V3(-80, 15, 0), to: [V3(80, 0, 0), V3(160, 0, 0)]), [30, 0])
    }
    func testItStopsBesideACubeAndSlidesAlongIt() {
        add(.cube, V3(40, 5, 0))
        let id = add(.cube, V3(0, 5, 0))
        var h = Hand(scene, moving: [id])
        // 30 is where their sides meet
        XCTAssertTrue(h.move(V3(29.5, 0, 0), along: [0, 1, 2], point: V3(repeating: 0.1), level: true))
        XCTAssertFalse(h.move(V3(31.5, 0, 4), along: [0, 1, 2], point: V3(repeating: 0.1), level: true))
        assertNear(h.at, V3(30, 0, 4))
        XCTAssertEqual(h.holds.map(\.axis), [0])
        XCTAssertEqual(h.holds.map(\.high), [true])
        XCTAssertEqual(h.words, "Touching cube 0")
        XCTAssertEqual(h.pull, 15, accuracy: 0.01)
    }
    func testAnAxisThatDoesNotMoveIsNotCaught() {
        add(.cube, V3(40, 5, 10.5))
        let id = add(.cube, V3(0, 5, 0))
        var h = Hand(scene, moving: [id])
        h.move(V3(40, 0, 0), along: [0], point: V3(repeating: 0.1), level: false)
        assertNear(h.at, V3(40, 0, 0))
    }
    func testFreeGoesThroughTheGround() {
        let id = add(.cube, V3(0, 5, 0))
        var h = Hand(scene, moving: [id])
        h.move(V3(0, -20, 0), along: [1], point: V3(repeating: 0.1), level: false)
        assertNear(h.at, .zero)
        XCTAssertEqual(h.words, "On the ground")
        h.move(V3(0, -20, 0), along: [1], point: V3(repeating: 0.1), level: false, free: true)
        assertNear(h.at, V3(0, -20, 0))
        XCTAssertNil(h.words)
    }
    func testAHillTapsWhenItMeetsWhatFloats() {
        addLand()
        let id = add(.cube, V3(-80, 30, 0))
        var h = Hand(scene, moving: [id])
        let taps = [V3(20, 0, 0), V3(80, 0, 0), V3(81, 0, 0)].map {
            h.move($0, along: [0, 1, 2], point: V3(repeating: 0.1), level: true)
        }
        XCTAssertEqual(taps, [false, true, false])
    }
}
