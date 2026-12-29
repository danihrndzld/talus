import XCTest
import simd

@testable import TalusCore

final class HandleTests: XCTestCase {
    private typealias P = SIMD2<Float>

    func testAPointBesideALineIsAsFarAsItsSide() {
        XCTAssertEqual(Handle.distance(P(5, 3), to: [P(0, 0), P(10, 0)]), 3)
    }
    func testAPointPastTheEndIsAsFarAsTheEnd() {
        XCTAssertEqual(Handle.distance(P(13, 4), to: [P(0, 0), P(10, 0)]), 5)
    }
    func testTheNearestPartOfALineCounts() {
        XCTAssertEqual(Handle.distance(P(12, 8), to: [P(0, 0), P(10, 0), P(10, 10)]), 2)
    }
    func testNoLineIsNeverNear() {
        XCTAssertEqual(Handle.distance(P(0, 0), to: []), .infinity)
    }

    func testARingTurnsTheWayAnObjectTurns() {
        for axis in 0..<3 {
            var up = V3.zero
            up[axis] = 1
            let start = Handle.onRing(.zero, axis: axis, radius: 2, angle: 0)
            let turned = simd_quatf(angle: 0.7, axis: up).act(start)
            assertNear(Handle.onRing(.zero, axis: axis, radius: 2, angle: 0.7), turned)
        }
    }
    func testADragAlongTheRingTurnsIt() {
        XCTAssertEqual(Handle.turn(P(30, 0), along: P(60, 0)), 0.5)
    }
    func testADragAcrossTheRingDoesNothing() {
        XCTAssertEqual(Handle.turn(P(0, 30), along: P(60, 0)), 0)
    }
    func testARingSeenFromItsEdgeDoesNotSpin() {
        XCTAssertEqual(Handle.turn(P(40, 0), along: P(1, 0)), 0.1)
    }

    private let square = [P(0, 0), P(10, 0), P(10, 10), P(0, 10)]
    func testHalfOfTheBoxIsEnough() {
        XCTAssertTrue(Handle.holds(P(5, -5), P(20, 20), square))
    }
    func testLessThanHalfOfTheBoxIsNotEnough() {
        XCTAssertFalse(Handle.holds(P(6, -5), P(20, 20), square))
    }
    func testARectangleInsideLargeLandDoesNotHoldIt() {
        XCTAssertFalse(Handle.holds(P(2, 2), P(6, 6), square))
    }
    func testARectangleBesideTheBoxInBothDirectionsDoesNotHoldIt() {
        XCTAssertFalse(Handle.holds(P(30, 30), P(90, 90), square))
    }
    func testAPlaneSeenFromItsEdgeIsHeldOnlyWhereItIs() {
        let edge = [P(0, 5), P(10, 5)]
        XCTAssertTrue(Handle.holds(P(-1, 0), P(11, 10), edge))
        XCTAssertFalse(Handle.holds(P(30, 30), P(90, 90), edge))
    }
    func testAnOutlineWithoutPointsIsNotHeld() {
        XCTAssertFalse(Handle.holds(P(0, 0), P(9, 9), []))
    }
}
