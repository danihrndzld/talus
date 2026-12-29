import XCTest

@testable import TalusCore

final class AnimationTests: XCTestCase {
    /// A cube with one position key per pair of time and x.
    private func moving(_ keys: [(Double, Float)], loop: LoopMode = .once) -> (Scene, UUID) {
        var s = Scene(), o = Object(.cube)
        o.loop = loop
        s.objects = [o]
        s.timeline.duration = 8
        for (t, x) in keys {
            s[o.id]!.xf.pos.x = x
            s.key(.transform, o.id, at: t)
        }
        return (s, o.id)
    }

    // MARK: recording
    func testAKeyAtTheSameFrameReplacesTheOldOne() {
        var (sut, id) = moving([(0, 0), (1, 5)])
        sut[id]!.xf.pos.x = 9
        sut.key(.transform, id, at: 1.01)
        XCTAssertEqual(sut.timeline.tracks[0].keys.times, [0, 1.01])
    }
    func testKeysAreKeptInOrderOfTime() {
        let (sut, _) = moving([(4, 0), (1, 5), (2, 3)])
        XCTAssertEqual(sut.timeline.tracks.map(\.keys.times), [[1, 2, 4]])
    }
    func testEachPropertyGroupHasItsOwnTrack() {
        var sut = Scene.starter(), lamp = Object(.light)
        lamp.light = Light()
        sut.objects.append(lamp)
        for kind in [TrackKind.transform, .material, .light, .terrain] { sut.key(kind, lamp.id, at: 0) }
        for kind in [TrackKind.camera, .sky] { sut.key(kind, nil, at: 0) }
        XCTAssertEqual(
            sut.timeline.tracks.map(\.keys.kind), [.transform, .material, .light, .camera, .sky],
            "a light has no terrain to record")
    }

    // MARK: editing keys
    func testAMovedKeyTakesItsPlaceInTime() {
        var (sut, _) = moving([(0, 0), (1, 5), (2, 3)])
        sut.timeline.tracks[0].keys.move(0, to: 1.5)
        XCTAssertEqual(sut.timeline.tracks[0].keys.times, [1, 1.5, 2])
    }
    func testAKeyCannotMoveBeforeTheStart() {
        var (sut, _) = moving([(1, 5)])
        sut.timeline.tracks[0].keys.move(0, to: -3)
        XCTAssertEqual(sut.timeline.tracks[0].keys.times, [0])
    }
    func testARemovedKeyIsGone() {
        var (sut, _) = moving([(0, 0), (1, 5), (2, 3)])
        sut.timeline.tracks[0].keys.remove(1)
        XCTAssertEqual(sut.timeline.tracks[0].keys.times, [0, 2])
    }
    func testAKeyThatDoesNotExistChangesNothing() {
        var (sut, _) = moving([(0, 0), (1, 5)])
        sut.timeline.tracks[0].keys.remove(2)
        sut.timeline.tracks[0].keys.move(2, to: 0)
        XCTAssertEqual(sut.timeline.tracks[0].keys.times, [0, 1])
    }
    func testScalingStretchesTheTimeOfEveryKey() {
        var (sut, _) = moving([(1, 0), (3, 5)])
        sut.timeline.tracks[0].keys.scale(2)
        XCTAssertEqual(sut.timeline.tracks[0].keys.times, [2, 6])
    }

    func testKeysOfEveryKindCanMove() {
        var sut = Scene(), land = Object(.terrain)
        land.terrain = .flat(2)
        land.light = Light()
        sut.objects = [land]
        for kind in [TrackKind.transform, .material, .light, .terrain] { sut.key(kind, land.id, at: 1) }
        for kind in [TrackKind.camera, .sky] { sut.key(kind, nil, at: 1) }
        for i in 0..<6 { sut.timeline.tracks[i].keys.move(0, to: 3) }
        XCTAssertEqual(sut.timeline.tracks.map(\.keys.times), [[Double]](repeating: [3], count: 6))
        for i in 0..<4 { sut.key(sut.timeline.tracks[i].keys.kind, land.id, at: 5) }
        for kind in [TrackKind.camera, .sky] { sut.key(kind, nil, at: 5) }
        XCTAssertEqual(sut.timeline.tracks.map(\.keys.times), [[Double]](repeating: [3, 5], count: 6))
    }

    // MARK: playing
    func testBetweenTwoKeysTheMoveIsEven() {
        let (sut, id) = moving([(0, 0), (4, 8)])
        assertNear(sut.at(1)[id]?.xf.pos, V3(2, 0, 0))
    }
    func testBeforeTheFirstAndAfterTheLastKeyNothingMoves() {
        let (sut, id) = moving([(1, 2), (2, 6)])
        assertNear([0, 7].map { sut.at($0)[id]!.xf.pos.x }, [2, 6])
    }
    func testThreeKeysMakeASmoothCurveThroughEachOfThem() {
        let (sut, id) = moving([(0, 0), (1, 8), (2, 0)])
        assertNear([0.5, 1, 1.5].map { sut.at($0)[id]!.xf.pos.x }, [4.5, 8, 4.5])
    }
    func testACurveDependsOnTheKeysAroundIt() {
        let (sut, id) = moving([(0, 2), (1, 8), (2, 0), (3, 4)])
        // half way, the four keys count -1/16, 9/16, 9/16 and -1/16
        XCTAssertEqual(sut.at(1.5)[id]!.xf.pos.x, 4.125, accuracy: 1e-3)
    }
    func testLoopsDecideWhatHappensAfterTheLastKey() {
        let expected: [(LoopMode, Float)] = [(.once, 8), (.repeat, 2), (.pendulum, 6), (.circular, 2)]
        for (loop, x) in expected {
            let (sut, id) = moving([(0, 0), (2, 8)], loop: loop)
            XCTAssertEqual(sut.at(2.5)[id]!.xf.pos.x, x, accuracy: 1e-3, loop.label)
        }
    }
    func testLoopsStartAgainAtTheirFirstKey() {
        let expected: [(LoopMode, Float)] = [(.once, 8), (.repeat, 6), (.pendulum, 2)]
        for (loop, x) in expected {
            let (sut, id) = moving([(1, 0), (3, 8)], loop: loop)
            XCTAssertEqual(sut.at(4.5)[id]!.xf.pos.x, x, accuracy: 1e-3, loop.label)
        }
    }
    func testAPendulumGoesForwardAgainInItsThirdTurn() {
        let (sut, id) = moving([(1, 0), (3, 8)], loop: .pendulum)
        XCTAssertEqual(sut.at(5.5)[id]!.xf.pos.x, 2, accuracy: 1e-3)
    }
    func testACircularLoopIsSmoothWhereItCloses() {
        let (closed, id) = moving([(0, 0), (1, 8), (2, 0)], loop: .circular)
        // the values around the first half are 8, 0, 8, 0, so it is steeper than an open curve
        XCTAssertEqual(closed.at(0.5)[id]!.xf.pos.x, 4, accuracy: 1e-3)
        XCTAssertEqual(closed.at(1.5)[id]!.xf.pos.x, 4, accuracy: 1e-3)
    }
    func testATimeCurveCanPlayAnAnimationBackwards() {
        var (sut, id) = moving([(0, 0), (8, 8)])
        sut.timeline.tracks[0].curve = [1, 0.75, 0.5, 0.25, 0]
        assertNear([0, 2, 8].map { sut.at($0)[id]!.xf.pos.x }, [8, 6, 0])
    }
    func testTheTimeCurveListKeepsItsPromises() {
        let middle = Dictionary(uniqueKeysWithValues: timeCurves.map { ($0.0, curveValue($0.1, 0.5)) })
        XCTAssertEqual(
            middle,
            [
                "Linear": 0.5, "Ease In": 0.25, "Ease Out": 0.75, "Ease Both": 0.5, "Hold": 0, "Reverse": 0.5,
                "There and Back": 1,
            ])
    }
    func testMaterialsAndLightsChangeOverTime() {
        var sut = Scene(), lamp = Object(.light)
        lamp.light = Light()
        sut.objects = [lamp]
        for (t, v) in [(0.0, Float(0)), (2, 1)] {
            sut[lamp.id]!.material.v.reflection = v
            sut[lamp.id]!.light!.v.intensity = v * 4
            sut.key(.material, lamp.id, at: t)
            sut.key(.light, lamp.id, at: t)
        }
        let now = sut.at(1)[lamp.id]!
        XCTAssertEqual(now.material.v.reflection, 0.5, accuracy: 1e-5)
        XCTAssertEqual(now.light!.v.intensity, 2, accuracy: 1e-5)
    }
    func testTheCameraAndTheSkyChangeOverTime() {
        var sut = Scene()
        for (t, v) in [(0.0, Float(0)), (2, 10)] {
            sut.camera.v.pos = V3(v, 0, 0)
            sut.sky.v.altitude = v
            sut.key(.camera, nil, at: t)
            sut.key(.sky, nil, at: t)
        }
        let now = sut.at(1)
        assertNear(now.camera.v.pos, V3(5, 0, 0))
        XCTAssertEqual(now.sky.v.altitude, 5, accuracy: 1e-4)
    }
    func testOnlyTheCameraAndTheSkyMoveAlongACurve() {
        var sut = Scene(), lamp = Object(.light)
        lamp.light = Light()
        sut.objects = [lamp]
        for (t, v) in [(0.0, Float(0)), (1, 8), (2, 0)] {
            sut.camera.v.pos = V3(v, 0, 0)
            sut.sky.v.altitude = v
            sut[lamp.id]!.material.v.reflection = v
            sut[lamp.id]!.light!.v.intensity = v
            for kind in [TrackKind.camera, .sky] { sut.key(kind, nil, at: t) }
            for kind in [TrackKind.material, .light] { sut.key(kind, lamp.id, at: t) }
        }
        let now = sut.at(0.5), o = now[lamp.id]!
        assertNear([now.camera.v.pos.x, now.sky.v.altitude], [4.5, 4.5])
        assertNear([o.material.v.reflection, o.light!.v.intensity], [4, 4])
    }
    /// Land with transform keys that clip it at 0 and then at 0.4.
    private var clippedLand: (Scene, UUID) {
        var s = Scene(), land = Object(.terrain)
        land.terrain = .flat(2)
        s.objects = [land]
        s.key(.transform, land.id, at: 0)
        s[land.id]!.terrain!.clipLow = 0.4
        s.key(.transform, land.id, at: 2)
        return (s, land.id)
    }
    func testTransformKeysMoveTheClippingOfLand() {
        let (sut, id) = clippedLand
        XCTAssertEqual(sut.at(1)[id]!.terrain!.clipLow, 0.2, accuracy: 1e-5)
    }
    func testTerrainKeysDecideTheClippingWhenThereAreAny() {
        var (sut, id) = clippedLand
        sut.key(.terrain, id, at: 0)
        XCTAssertEqual(sut.at(1)[id]!.terrain!.clipLow, 0.4, accuracy: 1e-5)
    }
    func testLandChangesBetweenTerrainsOfDifferentSize() {
        var sut = Scene(), land = Object(.terrain)
        land.terrain = Terrain(n: 2, h: [0, 0, 0, 0])
        sut.objects = [land]
        sut.key(.terrain, land.id, at: 0)
        sut[land.id]!.terrain = Terrain(n: 3, h: [Float](repeating: 1, count: 9))
        sut[land.id]!.terrain!.clipLow = 0.8
        sut.key(.terrain, land.id, at: 2)
        let now = sut.at(1)[land.id]!.terrain!
        assertNear(now.h, [0.5, 0.5, 0.5, 0.5])
        XCTAssertEqual(now.clipLow, 0.4, accuracy: 1e-5)
    }
    func testLandGoesEvenlyFromOneKeyToTheNext() {
        var sut = Scene(), land = Object(.terrain)
        sut.objects = [land]
        for (t, height, low, high) in [(0.0, Float(0.2), Float(0.2), Float(1)), (4, 1, 0.6, 0.6)] {
            land.terrain = Terrain(n: 2, h: [Float](repeating: height, count: 4))
            land.terrain!.clipLow = low
            land.terrain!.clipHigh = high
            sut.objects = [land]
            sut.key(.terrain, land.id, at: t)
        }
        let now = sut.at(1)[land.id]!.terrain!
        assertNear(now.h, [0.4, 0.4, 0.4, 0.4])
        assertNear([now.clipLow, now.clipHigh], [0.3, 0.9])
    }
    func testATorusChangesItsThicknessWithItsTransformKeys() {
        var sut = Scene(), ring = Object(.torus)
        sut.objects = [ring]
        for (t, r) in [(0.0, Float(0.1)), (2, 0.5)] {
            ring.torusRadius = r
            sut.objects = [ring]
            sut.key(.transform, ring.id, at: t)
        }
        XCTAssertEqual(sut.at(1)[ring.id]!.torusRadius, 0.3, accuracy: 1e-5)
    }
    func testATrackOfAMissingObjectIsIgnored() {
        var (sut, _) = moving([(0, 0), (2, 8)])
        sut.objects = []
        XCTAssertEqual(sut.at(1).objects, [])
    }
}
