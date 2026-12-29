import XCTest
import simd

@testable import TalusCore

final class NavigationTests: XCTestCase {
    private let picture = SIMD2<Float>(200, 100)

    /// At a height of 10, looking along z with a field of 90°: at distance d the picture is 2 d high.
    private func makeSut(_ pos: V3 = V3(0, 10, 0), yaw: Float = 0, pitch: Float = 0) -> CameraValues {
        var v = CameraValues()
        v.pos = pos
        v.yaw = yaw
        v.pitch = pitch
        v.fov = 90
        return v
    }
    private func pixel(_ p: V3, _ v: CameraValues) -> V3 {
        var c = Camera()
        c.v = v
        return View(c).project(p, picture).map { V3($0.x, $0.y, 0) } ?? V3(-1, -1, -1)
    }

    // MARK: orbit
    func testAQuarterTurnGoesToTheSideOfThePoint() {
        var sut = makeSut()
        sut.orbit(yaw: 90, pitch: 0, around: V3(0, 10, 20))
        assertNear(sut.pos, V3(-20, 10, 20))
    }
    func testOrbitKeepsThePointInItsPlace() {
        var sut = makeSut(yaw: 10, pitch: -5)
        sut.bank = 20
        let point = V3(4, 6, 30), before = pixel(point, sut)
        sut.orbit(yaw: 35, pitch: -25, around: point)
        assertNear(pixel(point, sut), before, 0.01)
    }
    func testOrbitStopsShortOfStraightDown() {
        var sut = makeSut()
        sut.orbit(yaw: 0, pitch: -200, around: V3(0, 10, 20))
        XCTAssertEqual(sut.pitch, -89)
    }
    func testOrbitDoesNotGoThroughTheFloor() {
        var sut = makeSut()
        sut.orbit(yaw: 0, pitch: 60, around: V3(0, 0, 20), floor: 0.5)
        assertNear(sut.pos, V3(0, 10, 0))
    }
    func testAViewUnderTheFloorCanStillRise() {
        var sut = makeSut(V3(0, -10, 0))
        sut.orbit(yaw: 0, pitch: -30, around: V3(0, -10, 20), floor: 0.5)
        assertNear(sut.pos, V3(0, 0, 20 - 20 * cos(Float.pi / 6)))
    }

    // MARK: zoom
    func testZoomHalvesTheDistance() {
        var sut = makeSut()
        sut.zoom(log(2), toward: V3(0, 10, 20))
        assertNear(sut.pos, V3(0, 10, 10))
    }
    func testZoomKeepsThePointInItsPlace() {
        var sut = makeSut(yaw: 10, pitch: -5)
        let point = V3(4, 6, 30), before = pixel(point, sut)
        sut.zoom(0.7, toward: point)
        assertNear(pixel(point, sut), before, 0.01)
    }
    func testZoomStopsJustBeforeThePoint() {
        var sut = makeSut()
        sut.zoom(50, toward: V3(0, 10, 20))
        assertNear(sut.pos, V3(0, 10, 19.5))
    }
    func testZoomInDoesNotPushAwayFromAPointThatIsTooNear() {
        var sut = makeSut()
        sut.zoom(1, toward: V3(0, 10, 0.2))
        assertNear(sut.pos, V3(0, 10, 0))
    }
    func testZoomOutDoesNotGoThroughTheFloor() {
        var sut = makeSut(V3(0, 1, 0))
        sut.zoom(-log(2), toward: V3(0, 11, 20), floor: 0.5)
        XCTAssertEqual(sut.pos.y, 0.5)
    }

    // MARK: pan
    func testPanKeepsTheGroundUnderThePointer() {
        var sut = makeSut()
        sut.pan(SIMD2(10, 5), depth: 20, height: 100)
        assertNear(pixel(V3(0, 10, 20), sut), V3(110, 55, 0), 0.01)
    }
    func testPanDoesNotGoThroughTheFloor() {
        var sut = makeSut()
        sut.pan(SIMD2(0, -100), depth: 20, height: 100, floor: 0.5)
        XCTAssertEqual(sut.pos.y, 0.5)
    }

    // MARK: walk
    func testWalkingGoesWhereTheEyesLook() {
        var sut = makeSut(yaw: 90)
        sut.walk(V3(0, 0, 5), land: nil)
        assertNear(sut.pos, V3(5, 10, 0))
    }
    func testRisingIsStraightUpWhenLookingDown() {
        var sut = makeSut(pitch: -45)
        sut.walk(V3(0, 5, 0), land: nil)
        assertNear(sut.pos, V3(0, 15, 0))
    }
    func testTheEyesStayAboveTheLand() {
        var sut = makeSut()
        sut.walk(V3(0, -9.5, 0), land: 4)
        XCTAssertEqual(sut.pos.y, 5.7, accuracy: 1e-4)
    }
    func testWalkingHighAboveTheLandKeepsTheHeight() {
        var sut = makeSut()
        sut.walk(V3(0, 0, 5), land: 2)
        assertNear(sut.pos, V3(0, 10, 5))
    }
    func testThePaceGrowsWithTheHeight() {
        assertNear([1, 100, 9000].map(CameraValues.pace(above:)), [8, 120, 400])
    }

    // MARK: moving to a place
    func testHalfWayTurnsTheShortWayRound() {
        XCTAssertEqual(makeSut(yaw: 170).mixed(makeSut(yaw: -170), 0.5).yaw, 180, accuracy: 1e-3)
    }
    func testHalfWayIsInTheMiddle() {
        assertNear(makeSut(V3(0, 10, 0)).mixed(makeSut(V3(20, 30, -8)), 0.5).pos, V3(10, 20, -4))
    }
    func testTheEndIsExactlyThePlace() {
        let end = makeSut(V3(1, 2, 3), yaw: -170)
        XCTAssertEqual(makeSut(yaw: 170).mixed(end, 1), end)
    }
}

final class TrailTests: XCTestCase {
    func testBackThenForwardReturnsToWhereYouWere() {
        var sut = Trail<String>()
        sut.leave("hill")
        XCTAssertEqual(sut.goBack(from: "lake"), "hill")
        XCTAssertEqual(sut.goForward(from: "hill"), "lake")
    }
    func testThereIsNothingBeforeTheFirstPlace() {
        var sut = Trail<String>()
        XCTAssertNil(sut.goBack(from: "lake"))
    }
    func testBackSkipsThePlaceYouAreIn() {
        var sut = Trail<String>()
        sut.leave("hill")
        sut.leave("lake")
        XCTAssertEqual(sut.goBack(from: "lake"), "hill")
    }
    func testBackIsOfferedOnlyWhenItLeadsSomewhereElse() {
        var sut = Trail<String>()
        XCTAssertFalse(sut.leadsBack(from: "hill"))
        sut.leave("hill")
        XCTAssertFalse(sut.leadsBack(from: "hill"))
        XCTAssertTrue(sut.leadsBack(from: "lake"))
    }
    func testForwardIsOfferedAfterGoingBack() {
        var sut = Trail<String>()
        sut.leave("hill")
        XCTAssertFalse(sut.leadsForward(from: "lake"))
        _ = sut.goBack(from: "lake")
        XCTAssertTrue(sut.leadsForward(from: "hill"))
    }
    func testANewPlaceForgetsTheWayForward() {
        var sut = Trail<String>()
        sut.leave("hill")
        _ = sut.goBack(from: "lake")
        sut.leave("hill")
        XCTAssertNil(sut.goForward(from: "sea"))
    }
    func testOnlyTheLatestPlacesAreKept() {
        var sut = Trail<String>(limit: 1)
        sut.leave("hill")
        sut.leave("lake")
        XCTAssertEqual(sut.goBack(from: "sea"), "lake")
        XCTAssertNil(sut.goBack(from: "lake"))
    }
}
