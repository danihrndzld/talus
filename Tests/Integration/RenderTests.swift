import CoreGraphics
import XCTest
import simd

@testable import TalusCore

/// Renders small pictures on the real GPU.
final class RenderTests: XCTestCase {
    /// What a camera at z = -50, looking along z, finds in the middle of its picture.
    private struct Hit { let object: Int?, distance: Float }
    private func look(_ s: Scene) throws -> Hit {
        var s = s
        s.camera.v.pos = V3(0, 0, -50)
        s.camera.v.pitch = 0
        let job = try Renderer.shared.get().job(s, width: 65, height: 65, mode: .objectID)
        try job.step()
        let p = job.pixel(32, 32)
        return Hit(object: p.y < 0 ? nil : Int(p.x) - 1, distance: p.y)
    }
    private func scene(_ objects: [Object]) -> Scene {
        var s = Scene()
        s.objects = objects
        return s
    }
    private func ball(_ op: BooleanOp = .neutral, z: Float = 0, size: Float = 20) -> Object {
        var o = Object(.sphere, "ball", Xform(pos: V3(0, 0, z), scale: V3(size, size, size)))
        o.boolean = op
        return o
    }
    /// The objects in one group, so that the solids among them cut each other.
    private func grouped(_ objects: Object...) -> Scene {
        var s = scene(objects)
        s.group(Set(objects.map(\.id)))
        return s
    }

    // MARK: shapes
    func testEveryShapeIsWhereItShouldBe() throws {
        let expected: [(Kind, Float)] = [
            (.sphere, 40), (.cylinder, 40), (.cube, 40), (.torus, 40), (.pyramid, 45), (.cone, 45),
        ]
        for (kind, distance) in expected {
            XCTAssertEqual(try look(scene([Object(kind)])).distance, distance, accuracy: 0.05, kind.rawValue)
        }
    }
    func testAMeshCubeIsWhereTheRealCubeIs() throws {
        var o = Object(.mesh), s = Scene()
        o.mesh = UUID()
        s.objects = [o]
        s.meshes[o.mesh!] = Mesh.primitive(Object(.cube))
        XCTAssertEqual(try look(s).distance, 40, accuracy: 0.05)
    }
    func testATerrainHidesWhatIsBehindItUntilItIsClipped() throws {
        var land = Object(.terrain), clipped = Object(.terrain)
        land.terrain = Terrain(n: 2, h: [0, 0, 1, 1])
        land.terrain!.solid = false
        clipped.terrain = land.terrain
        clipped.terrain!.clipHigh = 0.3
        XCTAssertEqual(try look(scene([land, ball(z: 30)])).object, 0)
        XCTAssertEqual(try look(scene([clipped, ball(z: 30)])).object, 1)
    }
    func testAHiddenGroupHidesWhatIsInside() throws {
        var group = Object(.group, "g", Xform(scale: V3(1, 1, 1))), inside = ball()
        group.hidden = true
        inside.parent = group.id
        XCTAssertNil(try look(scene([group, inside])).object)
    }

    // MARK: solids that cut each other
    func testANegativeSolidMakesADent() throws {
        XCTAssertEqual(
            try look(grouped(ball(.positive), ball(.negative, z: -10, size: 10))).distance, 45, accuracy: 0.05)
    }
    func testAnIntersectionKeepsTheCommonPart() throws {
        XCTAssertEqual(try look(grouped(ball(.positive), ball(.intersect, z: 8))).distance, 48, accuracy: 0.05)
    }
    func testSolidsWithNothingInCommonDisappear() throws {
        XCTAssertNil(try look(grouped(ball(.positive), ball(.intersect, z: 60))).object)
    }
    func testANegativeSolidAloneIsInvisible() throws {
        XCTAssertNil(try look(grouped(ball(.negative))).object)
    }
    func testANeutralObjectIsNotCut() throws {
        XCTAssertEqual(
            try look(grouped(ball(.neutral), ball(.negative, z: -10, size: 10))).distance, 40, accuracy: 0.05)
    }
    func testACutShapeCanCutAnother() throws {
        // the hole is a hollow ball around the front of the large one, so the stone in its middle stays
        var s = grouped(ball(.positive, z: -10, size: 10), ball(.negative, z: -10, size: 4))
        s.objects[2].boolean = .negative
        s.objects.append(ball(.positive))
        s.group([s.objects[2].id, s.objects[3].id])
        XCTAssertEqual(try look(s).distance, 40, accuracy: 0.05)
    }
    func testTheCameraCanBeInsideAHole() throws {
        var rock = Object(.cube, "rock", Xform(scale: V3(120, 120, 120)))
        rock.boolean = .positive
        XCTAssertEqual(try look(grouped(rock, ball(.negative, z: -50, size: 30))).distance, 15, accuracy: 0.05)
    }

    // MARK: colour
    func testATransparentPictureKeepsItsColours() throws {
        let half = CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        half.setFillColor(red: 1, green: 0, blue: 0, alpha: 0.5)
        half.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let p = pixels(half.makeImage()!, 8)
        XCTAssertEqual(p[0], 255, accuracy: 2)
        XCTAssertEqual(p[3], 128, accuracy: 1)
    }
    func testAPictureColoursTheObjectThatUsesIt() throws {
        let red = image([UInt8](repeating: 0, count: 64).enumerated().map { $0.offset % 4 == 0 ? 255 : 0 }, 4, 4)!
        var s = scene([Object(.cube)]), texture = Texture("photo")
        s.pictures = [Picture(name: "red", png: try XCTUnwrap(encode(red, as: .png)))]
        texture.picture = s.pictures[0].id
        s.objects[0].material.use(0, texture, mapping: 2, [.diffuseColor, .ambientColor])
        s.camera.v.pos = V3(0, 0, -50)
        s.camera.v.pitch = 0
        let job = try Renderer.shared.get().job(s, width: 9, height: 9)
        try job.step()
        let p = job.pixel(4, 4)
        XCTAssertGreaterThan(p.x, 20 * max(p.y, p.z), "only the haze adds a little green and blue")
    }
    func testEveryPresetGivesLight() throws {
        let renderer = try Renderer.shared.get()
        func brightness(_ s: Scene) throws -> Float {
            let job = try renderer.job(s, width: 48, height: 32)
            try job.step()
            let all = (0..<32).flatMap { y in (0..<48).map { x in job.pixel(x, y) } }
            XCTAssertTrue(all.allSatisfy { $0.x.isFinite && $0.x >= 0 })
            return all.reduce(0) { $0 + $1.x + $1.y + $1.z } / 4608
        }
        var s = Scene.starter()
        s.objects.append(Object(.sphere, "ball", Xform(pos: V3(0, 10, -60))))
        for m in Presets.materials.flatMap(\.items) {
            s.objects[1].material = m
            XCTAssertGreaterThan(try brightness(s), 0.02, m.name)
        }
        for sky in Presets.skies {
            s.sky = sky
            XCTAssertGreaterThan(try brightness(s), 0.003, sky.name)
        }
    }

    // MARK: work on the GPU
    /// macOS stops GPU work that holds up the screen, so even heavy scenes must be sent in short pieces.
    func testHeavyScenesUseShortSubmissions() throws {
        let renderer = try Renderer.shared.get(), all = Presets.materials.flatMap(\.items)
        var s = Scene.starter(), glass = Object(.sphere, "ball", Xform(pos: V3(0, 14, 0), scale: V3(24, 24, 24)))
        glass.material = all.first { $0.name == "Clear Glass" }!
        s.objects.append(glass)
        s.camera.v.pos = V3(0, 12, -50)
        s.camera.v.pitch = 0
        s.sky = Presets.skies.first { $0.name == "Ember Dusk" }!
        for name in ["Mud Flat", "Open Sea", "Ground Mist", "Cumulus Puff"] {
            s.objects[0].material = all.first { $0.name == name }!
            let job = try renderer.job(s, width: 640, height: 360)
            try job.step()
            try job.step()
            print("longest \(name) \(job.longest) s, two passes \(job.seconds) s")
            XCTAssertLessThan(job.longest, 0.04, name)
        }
    }
    func testInterruptedWorkIsSentAgain() throws {
        let job = try Renderer.shared.get().job(Scene.starter(), width: 200, height: 120)
        var submissions = 0
        job.interrupt = {
            submissions += 1
            return submissions < 40 && submissions % 3 == 0
        }
        for _ in 0..<3 { try job.step() }
        XCTAssertGreaterThan(submissions, 10)
        XCTAssertEqual(job.sample, 3)
        let samples = (0..<120).flatMap { y in (0..<200).map { x in job.pixel(x, y).w } }
        XCTAssertGreaterThanOrEqual(samples.min()!, 3, "no tile is missing")
    }
    func testRepeatedTilesDoNotChangeTheColour() throws {
        let renderer = try Renderer.shared.get(), s = Scene.starter()
        let calm = try renderer.job(s, width: 200, height: 120), broken = try renderer.job(s, width: 200, height: 120)
        var submissions = 0
        broken.interrupt = {
            submissions += 1
            return submissions % 3 == 0
        }
        for _ in 0..<3 {
            try calm.step()
            try broken.step()
        }
        let gaps = (0..<24000).map { k in
            let a = calm.pixel(k % 200, k / 200), b = broken.pixel(k % 200, k / 200)
            return simd_reduce_max(abs(a / a.w - b / b.w))
        }
        XCTAssertLessThan(gaps.max()!, 0.35)
    }
    func testRenderingCanContinueAfterItGaveUp() throws {
        let job = try Renderer.shared.get().job(Scene.starter(), width: 32, height: 32)
        job.interrupt = { true }
        XCTAssertThrowsError(try job.step())
        job.interrupt = { false }
        try job.step()
        XCTAssertEqual(job.sample, 1)
    }
    func testACancelledPassDoesNotCount() throws {
        let job = try Renderer.shared.get().job(Scene.starter(), width: 32, height: 32)
        try job.step { true }
        XCTAssertEqual(job.sample, 0)
    }
    func testAPreviewStartsCoarseAndThenCountsSamples() throws {
        let job = try Renderer.shared.get().job(Scene.starter(), width: 32, height: 32, progressive: true)
        let counts = try (0..<4).map { _ in
            try job.step()
            return job.sample
        }
        XCTAssertEqual(counts, [0, 0, 1, 2])
    }
    func testAFinishedPictureHasTheChosenSize() throws {
        let i = try Renderer.shared.get().image(Scene.starter(), width: 40, height: 30, samples: 2)
        XCTAssertEqual([i.width, i.height], [40, 30])
    }
    func testAPictureWithoutPixelsIsRefused() throws {
        let renderer = try Renderer.shared.get()
        XCTAssertThrowsError(try renderer.job(Scene(), width: 0, height: 10))
        XCTAssertThrowsError(try renderer.job(Scene(), width: 10, height: 20000))
    }
}
