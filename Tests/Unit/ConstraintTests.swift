import XCTest
import simd

@testable import TalusCore

final class ConstraintTests: XCTestCase {
    /// A path along x from 0 to 10, moved 5 up, and a cube that follows it.
    private func follower(at u: Float, closed: Bool = false, align: Bool = false) -> (Scene, UUID) {
        var s = Scene(), path = Object(.path, nil, Xform(pos: V3(0, 5, 0), scale: V3(1, 1, 1))), o = Object(.cube)
        path.points = [V3(0, 0, 0), V3(10, 0, 0)]
        path.closed = closed
        o.followPath = path.id
        o.pathPosition = u
        o.alignToPath = align
        s.objects = [path, o]
        return (s, o.id)
    }
    /// An object at 1, 1, 1 with a target that is `p` away from it.
    private func pointing(_ kind: Kind, at p: V3) -> Object {
        var s = Scene(), o = Object(kind, nil, Xform(pos: V3(1, 1, 1)))
        let target = Object(.sphere, nil, Xform(pos: V3(1, 1, 1) + p))
        o.target = target.id
        s.objects = [o, target]
        return s.at(0)[o.id]!
    }

    func testAFollowerStandsOnItsPath() {
        let (sut, id) = follower(at: 0.5)
        assertNear(sut.at(0)[id]?.xf.pos, V3(5, 5, 0))
    }
    func testAnOpenPathEndsAtItsLastPoint() {
        let (sut, id) = follower(at: 3)
        assertNear(sut.at(0)[id]?.xf.pos, V3(10, 5, 0))
    }
    func testAClosedPathReturnsToItsStart() {
        let (sut, id) = follower(at: 2, closed: true)
        assertNear(sut.at(0)[id]?.xf.pos, V3(0, 5, 0))
    }
    func testAClosedPathGoesRoundAgain() {
        let (sut, id) = follower(at: 1.25, closed: true)
        assertNear(sut.at(0)[id]?.xf.pos, V3(5, 5, 0))
    }
    /// Half way between two points, the four points around count -1/16, 9/16, 9/16 and -1/16.
    func testAPathBendsBeforeAndAfterACorner() {
        for (u, p) in [(Float(0.25), V3(5, 5, -0.625)), (0.75, V3(10.625, 5, 5))] {
            var (sut, id) = follower(at: u)
            sut.objects[0].points = [.zero, V3(10, 0, 0), V3(10, 0, 10)]
            assertNear(sut.at(0)[id]?.xf.pos, p)
        }
    }
    func testAnAlignedFollowerTurnsWithTheBend() {
        var (sut, id) = follower(at: 0.75, align: true)
        sut.objects[0].points = [.zero, V3(10, 0, 0), V3(10, 0, 10)]
        // the curve moves by -1.25, 0, 12.5 per unit there
        assertNear(normalize(sut.at(0)[id]!.xf.matrix.dir(V3(0, 0, 1))), V3(-0.0995, 0, 0.995))
    }
    func testAnAlignedFollowerLooksAlongThePath() {
        let (sut, id) = follower(at: 0.5, align: true)
        assertNear(sut.at(0)[id]!.xf.matrix.dir(V3(0, 0, 1)) / 20, V3(1, 0, 0))
    }
    func testAFollowerInsideAGroupStillStandsOnThePath() {
        var (sut, id) = follower(at: 0.5)
        let group = Object(.group, nil, Xform(pos: V3(100, 0, 0), scale: V3(2, 2, 2)))
        sut.objects.append(group)
        sut[id]!.parent = group.id
        let now = sut.at(0)
        assertNear(now.worlds()[id]?.point(.zero), V3(5, 5, 0))
    }
    func testAPathWithoutPointsKeepsItsFollowerAtItsOrigin() {
        var (sut, id) = follower(at: 0.5)
        sut.objects[0].points = []
        assertNear(sut.at(0)[id]?.xf.pos, V3(0, 5, 0))
    }
    func testAPathWithOnePointKeepsItsFollowerThere() {
        var (sut, id) = follower(at: 0.5)
        sut.objects[0].points = [V3(3, 0, 0)]
        assertNear(sut.at(0)[id]?.xf.pos, V3(3, 5, 0))
    }
    func testAnObjectTurnsItsFrontToItsTarget() {
        let o = pointing(.cube, at: V3(3, 4, 0))
        assertNear(normalize(o.xf.matrix.dir(V3(0, 0, 1))), V3(0.6, 0.8, 0))
    }
    func testALightShinesDownOnItsTarget() {
        let o = pointing(.light, at: V3(3, 4, 0))
        assertNear(normalize(o.xf.matrix.dir(V3(0, -1, 0))), V3(0.6, 0.8, 0))
    }
    func testATargetInTheSamePlaceChangesNothing() {
        XCTAssertEqual(pointing(.cube, at: .zero).xf.rot, .zero)
    }
    func testTheCameraLooksAtItsTarget() {
        var sut = Scene()
        sut.objects = [Object(.sphere, nil, Xform(pos: V3(0, 14, 0)))]
        sut.camera.v.pos = V3(-50, 14, 0)
        sut.camera.target = sut.objects[0].id
        assertNear(View(sut.at(0).camera).forward, V3(1, 0, 0))
    }
    func testTheCameraMovesWithItsParent() {
        var sut = Scene()
        sut.objects = [Object(.sphere, nil, Xform(pos: V3(0, 7, 0)))]
        sut.camera.v.pos = V3(1, 1, 1)
        sut.camera.parent = sut.objects[0].id
        assertNear(sut.at(0).camera.v.pos, V3(1, 8, 1))
    }
    func testATravellingCameraReachesTheEndOfItsPathWithTheAnimation() {
        var (sut, _) = follower(at: 0)
        sut.camera.followPath = sut.objects[0].id
        sut.camera.travel = true
        sut.timeline.duration = 4
        assertNear(sut.at(2).camera.v.pos, V3(5, 5, 0))
    }
    /// A ship with one key per second at these places.
    private func ship(_ places: V3...) -> (Scene, UUID) {
        var s = Scene()
        s.objects = [Object(.cube, "Ship")]
        for (t, p) in places.enumerated() {
            s.objects[0].xf.pos = p
            s.key(.transform, s.objects[0].id, at: Double(t))
        }
        return (s, s.objects[0].id)
    }
    func testMotionTurnsIntoAPathThatTheObjectFollows() {
        var (sut, id) = ship(.zero, V3(10, 0, 0), V3(10, 0, 30))

        let path = sut.convertMotionToPath(id)

        XCTAssertEqual(path.flatMap { sut[$0] }?.points, [.zero, V3(10, 0, 0), V3(10, 0, 30)])
        XCTAssertEqual(path.flatMap { sut[$0] }?.xf.scale, V3(1, 1, 1))
        assertNear(sut.at(1)[id]?.xf.pos, V3(10, 0, 0))
        assertNear(sut.at(2)[id]?.xf.pos, V3(10, 0, 30))
    }
    func testOneKeyIsNotMotion() {
        var (sut, id) = ship(V3(10, 0, 0))
        XCTAssertNil(sut.convertMotionToPath(id))
    }
    func testAnObjectWithoutMotionMakesNoPath() {
        var sut = Scene.starter()
        XCTAssertNil(sut.convertMotionToPath(sut.objects[0].id))
        XCTAssertEqual(sut.objects.count, 1)
    }
}
