import XCTest
import simd

@testable import TalusCore

final class ViewTests: XCTestCase {
    /// At the origin, looking along z, with a scale of 1: at distance d the picture is 2 d high.
    private func sut(_ p: Projection = .perspective) -> View {
        View(pos: .zero, right: V3(1, 0, 0), up: V3(0, 1, 0), forward: V3(0, 0, 1), scale: 1, projection: p)
    }
    private let picture = SIMD2<Float>(200, 100)

    func testAPointAheadIsInTheMiddle() {
        XCTAssertEqual(sut().project(V3(0, 0, 10), picture), SIMD2(100, 50))
    }
    func testUpIsTheTopOfThePicture() {
        XCTAssertEqual(sut().project(V3(0, 10, 10), picture), SIMD2(100, 0))
    }
    func testAWidePictureShowsMoreToTheSides() {
        XCTAssertEqual(sut().project(V3(10, 0, 10), picture), SIMD2(150, 50))
    }
    func testAPointBehindTheCameraIsNotInThePicture() {
        XCTAssertNil(sut().project(V3(0, 0, -1), picture))
    }
    func testAFlatViewIgnoresTheDistance() {
        XCTAssertEqual(sut(.orthographic).project(V3(0, 1, -70), picture), SIMD2(100, 0))
    }
    func testTheCameraTurnsRightAndLooksUp() {
        var c = Camera()
        c.v.yaw = 90
        c.v.pitch = 0
        assertNear(View(c).forward, V3(1, 0, 0))
        c.v.yaw = 0
        c.v.pitch = 90
        assertNear(View(c).forward, V3(0, 1, 0))
    }
}
final class XformTests: XCTestCase {
    func testAMatrixGivesBackItsPlaceTurnAndSize() {
        for rot in [V3(10, 20, 30), V3(-80, 170, -45), V3(0, -90, 0), V3(90, 35, 0)] {
            let m = Xform(pos: V3(1, 2, 3), rot: rot, scale: V3(2, 5, 0.5)).matrix
            let sut = Xform(m)
            assertNear(sut.pos, V3(1, 2, 3))
            assertNear(sut.scale, V3(2, 5, 0.5))
            for p in [V3(1, 0, 0), V3(0, 1, 0), V3(0, 0, 1)] { assertNear(sut.matrix.dir(p), m.dir(p), 1e-2) }
        }
    }
    func testAMirroredMatrixStaysMirrored() {
        var m = matrix_identity_float4x4
        m[0].x = -3
        assertNear(Xform(m).matrix.dir(V3(1, 1, 1)), V3(-3, 1, 1))
    }
}
