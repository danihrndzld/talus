import XCTest
import simd

@testable import TalusCore

final class EditingTests: XCTestCase {
    private func ball(_ name: String, _ pos: V3 = .zero, in parent: Object? = nil) -> Object {
        var o = Object(.sphere, name, Xform(pos: pos, scale: V3(2, 2, 2)))
        o.parent = parent?.id
        return o
    }
    private func scene(_ objects: Object...) -> Scene {
        var s = Scene()
        s.objects = objects
        return s
    }
    private func place(_ o: Object, _ s: Scene) -> V3? { s.worlds()[o.id]?.point(.zero) }
    /// A group turned a quarter and twice as large, 10 to the right.
    private let turned = Object(.group, "turned", Xform(pos: V3(10, 0, 0), rot: V3(0, 90, 0), scale: V3(2, 2, 2)))

    // MARK: groups
    func testAChildFollowsTheMoveTheTurnAndTheSizeOfItsGroup() {
        let a = ball("a", V3(0, 0, 3), in: turned)
        assertNear(place(a, scene(turned, a)), V3(16, 0, 0))
    }
    func testAChildCanRefusePartsOfItsParentsPlace() {
        let expected: [(WritableKeyPath<Object, Bool>, V3)] = [
            (\.inheritMove, V3(6, 4, -2)), (\.inheritRotate, V3(12, 4, 6)), (\.inheritScale, V3(13, 2, -1)),
        ]
        for (part, p) in expected {
            var a = ball("a", V3(1, 2, 3), in: turned)
            a[keyPath: part] = false
            assertNear(place(a, scene(turned, a)), p)
        }
    }
    func testANewGroupSitsInTheMiddleOfItsObjects() {
        let a = ball("a", V3(-10, 0, 0)), b = ball("b", V3(20, 0, 0))
        var sut = scene(a, b)
        let g = sut.group([a.id, b.id])
        assertNear(g.flatMap { sut[$0] }?.xf.pos, V3(5, 0, 0))
        assertNear(place(b, sut), V3(20, 0, 0))
    }
    func testGroupingAParentWithItsChildKeepsTheChildInsideTheParent() {
        let a = ball("a", in: turned)
        var sut = scene(turned, a)
        sut.group([turned.id, a.id])
        XCTAssertEqual(sut[a.id]?.parent, turned.id)
    }
    func testGroupsAreNumberedInOrder() {
        let a = ball("a"), b = ball("b")
        var sut = scene(a, b)
        sut.group([a.id])
        sut.group([b.id])
        XCTAssertEqual(sut.objects.map(\.name), ["a", "b", "Group 1", "Group 2"])
    }
    func testGroupingNothingMakesNoGroup() {
        var sut = scene(ball("a"))
        XCTAssertNil(sut.group([]))
    }
    func testUngroupingLeavesTheObjectsInPlace() {
        let a = ball("a", V3(0, 0, 3), in: turned)
        var sut = scene(turned, a)
        sut.ungroup(turned.id)
        XCTAssertEqual(sut.objects.map(\.name), ["a"])
        assertNear(place(a, sut), V3(16, 0, 0))
    }
    func testAnObjectCannotGoInsideItsOwnChild() {
        let a = ball("a", in: turned)
        var sut = scene(turned, a)
        sut.reparent(turned.id, to: a.id)
        XCTAssertNil(sut[turned.id]?.parent)
    }

    // MARK: size
    func testBoundsHoldTheWholeObject() {
        var ring = Object(.torus)
        ring.torusRadius = 0.5
        let expected: [(Object, V3)] = [
            (Object(.cube), V3(10, 10, 10)), (Object(.disc), V3(10, 0, 10)), (ring, V3(10, 5, 10)),
            (Object(.plane), .zero),
        ]
        for (o, half) in expected { assertNear(scene(o).bounds(o, scene(o).worlds()).1, half) }
    }
    func testAGroupIsAsLargeAsItsObjectsWithoutTheEndlessPlanes() {
        let group = Object(.group, nil, Xform(scale: V3(1, 1, 1)))
        var sea = Object(.plane, nil, Xform(pos: V3(500, 0, 0)))
        sea.parent = group.id
        let sut = scene(group, ball("a", V3(1, 0, 0), in: group), sea), b = sut.bounds(group, sut.worlds())
        assertNear(b.0, V3(0, -1, -1))
        assertNear(b.1, V3(2, 1, 1))
    }
    func testAnEmptyGroupHasNoSize() {
        let sut = scene(turned), b = sut.bounds(turned, sut.worlds())
        XCTAssertEqual([b.0, b.1], [V3(10, 0, 0), V3(10, 0, 0)])
    }

    // MARK: delete
    func testDeletingAGroupDeletesWhatIsInside() {
        let a = ball("a", in: turned), b = ball("b")
        var sut = scene(turned, a, b)
        sut.delete([turned.id])
        XCTAssertEqual(sut.objects.map(\.name), ["b"])
    }
    func testDeletingAnotherParentLeavesItsChildInPlace() {
        let parent = ball("parent", V3(5, 0, 0)), a = ball("a", V3(1, 0, 0), in: parent)
        var sut = scene(parent, a)
        sut.delete([parent.id])
        XCTAssertNil(sut[a.id]?.parent)
        assertNear(place(a, sut), V3(7, 0, 0))
    }
    func testDeletingAnObjectLeavesOtherGroupsTogether() {
        let a = ball("a", in: turned), b = ball("b")
        var sut = scene(turned, a, b)
        sut.delete([b.id])
        XCTAssertEqual(sut[a.id]?.parent, turned.id)
    }
    func testDeletingAnObjectClearsEveryLinkToIt() {
        let gone = ball("gone")
        var a = ball("a"), sut = scene(gone)
        a.target = gone.id
        a.followPath = gone.id
        sut.objects.append(a)
        sut.camera.target = gone.id
        sut.camera.parent = gone.id
        sut.camera.followPath = gone.id
        sut.key(.transform, gone.id, at: 0)
        sut.key(.camera, nil, at: 0)

        sut.delete([gone.id])

        XCTAssertEqual([sut.objects[0].target, sut.objects[0].followPath], [nil, nil])
        XCTAssertEqual([sut.camera.target, sut.camera.parent, sut.camera.followPath], [nil, nil, nil])
        XCTAssertEqual(sut.timeline.tracks.map(\.keys.kind), [.camera])
    }
    func testAMeshIsDeletedWithTheLastObjectThatUsesIt() {
        var a = Object(.mesh), b = Object(.mesh)
        a.mesh = UUID()
        b.mesh = UUID()
        var sut = scene(a, b)
        sut.meshes = [a.mesh!: Mesh(), b.mesh!: Mesh()]
        sut.delete([a.id])
        XCTAssertEqual(Array(sut.meshes.keys), [b.mesh])
    }

    // MARK: copy and merge
    func testEachCopyGoesOneStepFurther() {
        let a = ball("a", V3(1, 0, 0))
        var sut = scene(a)
        sut.copy([a], step: Xform(pos: V3(10, 0, 0), rot: V3(0, 5, 0), scale: V3(2, 1, 1)), times: 2)
        XCTAssertEqual(sut.objects.map(\.xf.pos.x), [1, 11, 21])
        XCTAssertEqual(sut.objects.map(\.xf.rot.y), [0, 5, 10])
        XCTAssertEqual(sut.objects.map(\.xf.scale.x), [2, 4, 8])
    }
    func testACopyWithoutAStepIsTheSameSizeInTheSamePlace() {
        let a = ball("a", V3(1, 0, 0))
        var sut = scene(a)
        sut.copy([a])
        XCTAssertEqual(sut.objects.map(\.xf), [a.xf, a.xf])
    }
    func testACopiedGroupKeepsItsOwnLinksInside() {
        var a = ball("a", in: turned)
        let b = ball("b", in: turned)
        a.target = b.id
        var sut = scene(turned, a, b)

        let top = sut.copy([turned, a, b])

        let new = Array(sut.objects[3...])
        XCTAssertEqual(top, [new[0].id])
        XCTAssertEqual([new[1].parent, new[2].parent], [new[0].id, new[0].id])
        XCTAssertEqual(new[1].target, new[2].id, "the copy looks at the copy")
    }
    func testAPastedObjectWithoutItsGroupStandsAlone() {
        let a = ball("a", in: turned)
        var sut = Scene()
        sut.copy([a])
        XCTAssertNil(sut.objects[0].parent)
    }
    func testMergingAddsOnlyWhatIsNew() {
        let a = ball("a"), b = ball("b")
        var sut = scene(a), other = scene(a, b)
        other.pictures = [Picture(name: "p", png: Data())]
        other.key(.transform, b.id, at: 0)
        other.key(.camera, nil, at: 0)

        sut.merge(other)

        XCTAssertEqual(sut.objects.map(\.name), ["a", "b"])
        XCTAssertEqual(sut.pictures.map(\.name), ["p"])
        XCTAssertEqual(sut.timeline.tracks.map(\.keys.kind), [.transform], "the camera keys stay out")
    }
}
