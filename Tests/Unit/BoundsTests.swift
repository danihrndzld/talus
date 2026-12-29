import XCTest
import simd

@testable import TalusCore

/// The box of a shape in the world is as small as the shape allows, also when it is turned.
final class BoundsTests: XCTestCase {
    private func box(_ k: Kind, _ rot: V3, _ size: V3) -> (V3, V3) {
        let o = Object(k, "shape", Xform(pos: .zero, rot: rot, scale: size))
        var s = Scene()
        s.objects = [o]
        return s.bounds(o, s.worlds())
    }
    private func half(_ k: Kind, _ rot: V3, _ size: V3 = V3(20, 20, 20)) -> V3 {
        let b = box(k, rot, size)
        return (b.1 - b.0) / 2
    }
    func testASphereIsAsBigFromEverySide() {
        assertNear(half(.sphere, V3(30, 45, 60)), V3(10, 10, 10))
    }
    func testACylinderTurnedAroundItselfKeepsItsBox() {
        assertNear(half(.cylinder, V3(0, 45, 0)), V3(10, 10, 10))
    }
    func testACylinderOnItsSideIsRoundTheOtherWay() {
        assertNear(half(.cylinder, V3(0, 0, 90), V3(20, 60, 20)), V3(30, 10, 10))
    }
    func testADiscTurnedAroundItselfKeepsItsBox() {
        assertNear(half(.disc, V3(0, 45, 0)), V3(10, 0, 10))
    }
    func testATorusTurnedAroundItselfKeepsItsBox() {
        let h = half(.torus, V3(0, 45, 0))
        assertNear(V3(h.x, 0, h.z), V3(10, 0, 10))
    }
    func testAConeOnItsSideReachesFromItsTipToItsBase() {
        let b = box(.cone, V3(0, 0, 90), V3(20, 40, 20))
        assertNear((b.1 - b.0) / 2, V3(20, 10, 10))
    }
    func testAConeAtAnAngleEndsAtItsTip() {
        // turned 45° around z, the tip of a cone 20 high is 10 · sin 45° from the middle
        let b = box(.cone, V3(0, 0, 45), V3(20, 20, 20))
        XCTAssertEqual(b.1.y, 7.071, accuracy: 0.001)
        XCTAssertEqual(b.0.y, -14.142, accuracy: 0.001)
    }
}
