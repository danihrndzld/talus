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
    func testTheSecondSideOfALatticeCanBeCloserThanTheFirst() throws {
        var land = Object(.terrain)
        land.xf = Xform(pos: V3(1, 2, 0), rot: V3(90, 0, 0), scale: V3(20, 20, 20))
        land.terrain = Terrain(n: 5, h: [Float](repeating: 0.5, count: 25))
        land.terrain!.lattice = true
        XCTAssertEqual(try look(scene([land])).distance, 45, accuracy: 0.05)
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

    /// A block of clear glass that takes no light away, in an even grey sky, must look like the sky.
    func testLightDoesNotGetLostInGlass() throws {
        var glass = Object(.pyramid, "glass", Xform(pos: V3(0, 0, 0), rot: V3(20, 30, 0), scale: V3(24, 24, 24)))
        glass.material = Material("glass") {
            $0.v.transparency = 1
            $0.v.refraction = 1.5
            $0.v.reflection = 0.4
            $0.v.diffusion = 0
            $0.v.ambience = 0
        }
        var s = scene([glass])
        s.sky.mode = 3
        s.sky.v.skyColor = V3(0.5, 0.5, 0.5)
        s.camera.v.pos = V3(0, 0, -50)
        s.camera.v.pitch = 0
        let job = try Renderer.shared.get().job(s, width: 64, height: 64)
        for _ in 0..<16 { try job.step() }
        let mean = (0..<4096).map { k in job.pixel(k % 64, k / 64) }.map { $0.x / $0.w }
        XCTAssertEqual(mean[0], 0.5, accuracy: 0.01, "the sky beside the glass")
        XCTAssertGreaterThan(mean.min()!, 0.4)
    }

    func testTheFirstSixPanesOfGlassTintTheLight() throws {
        var lamp = Object(.light)
        lamp.light = Light()
        lamp.xf.pos = V3(20, 0, -30)
        var s = scene([ball(), lamp])
        s.camera.v.pos = V3(0, 0, -50)
        s.camera.v.pitch = 0
        s.sky.mode = 3
        s.sky.sunOn = false
        s.sky.v.altitude = 30
        s.sky.v.ambient = .zero
        func red() throws -> Float {
            let job = try Renderer.shared.get().job(s, width: 9, height: 9)
            try job.step()
            return job.pixel(4, 4).x
        }
        let clear = try red()
        XCTAssertGreaterThan(clear, 0.1)
        for i in 1...7 {
            var pane = Object(.plane)
            pane.xf = Xform(pos: V3(Float(2 * i), 0, 0), rot: V3(0, 0, 90))
            pane.material.v.transparency = 0.8
            s.objects.append(pane)
        }
        XCTAssertEqual(try red(), clear * pow(0.8, 6), accuracy: 0.0001)
    }

    // MARK: programs and samples
    /// Everything at once: solids, volumes, clear and rough materials, lights that show, clouds and fog.
    private func everything() -> Scene {
        let all = Presets.materials.flatMap(\.items)
        func made(_ k: Kind, _ x: Float, _ y: Float, _ material: String) -> Object {
            var o = Object(k, material, Xform(pos: V3(x, y, 0), rot: V3(20, 30, 0), scale: V3(12, 12, 12)))
            o.material = all.first { $0.name == material }!
            return o
        }
        var s = grouped(ball(.positive, size: 12), ball(.negative, z: -6, size: 8)), lamp = Object(.light)
        lamp.xf = Xform(pos: V3(0, 22, -10), scale: V3(8, 8, 8))
        lamp.light = Light(.spot)
        lamp.light!.v.visible = 1
        var crystal = made(.terrain, 14, 12, "Emerald Glass"), rock = made(.mesh, -14, 12, "Granite")
        crystal.terrain = .make(.crystals, n: 65, seed: 3)
        crystal.terrain!.lattice = true
        let id = UUID()
        s.meshes[id] = .stone(seed: 2)
        rock.mesh = id
        s.objects += [
            lamp, crystal, rock, made(.torus, -14, -8, "Gold"), made(.cylinder, 14, -8, "Clear Glass"),
            made(.cube, 0, 16, "Cumulus Puff"),
            Object(.plane, "ground", Xform(pos: V3(0, -14, 0))),
        ]
        s.sky.v.fogAmount = 0.2
        s.camera.v.pos = V3(0, 4, -60)
        s.camera.v.pitch = 0
        return s
    }
    private func colours(_ job: Renderer.Job) -> [SIMD4<Float>] {
        (0..<job.width * job.height).map { k in
            let p = job.pixel(k % job.width, k / job.width)
            return p / p.w
        }
    }
    /// The biggest difference in the colour of a pixel, and the mean over all of them. 1 is white.
    private func gap(_ a: [SIMD4<Float>], _ b: [SIMD4<Float>]) -> (most: Float, mean: Float) {
        let gaps = zip(a, b).map { simd_reduce_max(abs(simd_clamp($0, .zero, .one) - simd_clamp($1, .zero, .one))) }
        return (gaps.max()!, gaps.reduce(0, +) / Float(gaps.count))
    }
    func testTheProgramsOfASceneDrawWhatTheGeneralOnesDraw() throws {
        let renderer = try Renderer()
        for s in [Scene.starter(), everything()] {
            func picture() throws -> [SIMD4<Float>] {
                let job = try renderer.job(s, width: 160, height: 90)
                try job.step()
                return colours(job)
            }
            let general = try picture(), features = GPUScene(s, selection: [], cache: .init()).features
            renderer.programs.compile(features)
            XCTAssertEqual(renderer.programs.best(features, compile: false).1, features, "still the general ones")
            XCTAssertLessThan(gap(general, try picture()).mean, 0.0005)
        }
    }
    func testPixelsThatAreDoneGetNoMoreSamples() throws {
        let renderer = try Renderer.shared.get(), s = everything()
        let sut = try renderer.job(s, width: 160, height: 90), all = try renderer.job(s, width: 160, height: 90)
        all.settles = false
        while sut.sample < 64 { try sut.step(to: 64) }
        while all.sample < 64 { try all.step(to: 64) }

        XCTAssertEqual([sut.sample, all.sample], [64, 64])
        let counts = (0..<14400).map { Int(sut.pixel($0 % 160, $0 / 160).w) }
        XCTAssertGreaterThanOrEqual(counts.min()!, 8, "the first check comes after 8 samples")
        XCTAssertLessThan(counts.reduce(0, +), 14400 * 48)
        XCTAssertEqual(all.pixel(0, 0).w, 64)
        let steps = gap(colours(sut), colours(all))
        XCTAssertLessThan(steps.mean * 255, 0.3, "of the 255 steps of a screen")
        XCTAssertLessThan(steps.most * 255, 8)
    }
    func testWaitingRaysStayWithTheirPixelsWhenARegionMovesTheirPaths() throws {
        let renderer = try Renderer.shared.get(), s = everything()
        let all = try renderer.job(s, width: 97, height: 53), crop = try renderer.job(s, width: 97, height: 53)
        crop.region = (17, 7, 61, 37)
        try all.step()
        try crop.step()
        var most: Float = 0
        for y in 7..<44 {
            for x in 17..<78 {
                most = max(most, simd_reduce_max(abs(all.pixel(x, y) - crop.pixel(x, y))))
            }
        }
        XCTAssertLessThan(most, 0.0001)
    }
    func testARegionLeavesTheRestAlone() throws {
        let job = try Renderer.shared.get().job(Scene.starter(), width: 50, height: 40)
        job.region = (10, 20, 13, 7)
        while job.sample < 32 { try job.step(to: 32) }
        let touched = (0..<2000).filter { job.pixel($0 % 50, $0 / 50).w > 0 }
        XCTAssertEqual(touched.count, 91)
        XCTAssertTrue(touched.allSatisfy { (10..<23).contains($0 % 50) && (20..<27).contains($0 / 50) })
    }

    // MARK: work on the GPU
    /// Volumes start with few paths and get more. The new ones start in memory that still holds the paths of an earlier picture.
    func testMorePathsBringNothingFromAnEarlierPicture() throws {
        var s = Scene(), cloud = Object(.sphere, "cloud", Xform(pos: V3(0, 14, 0), scale: V3(24, 24, 24)))
        cloud.material = Presets.materials.flatMap(\.items).first { $0.name == "Cumulus Puff" }!
        s.objects = [cloud]
        func colours(_ sky: String) throws -> [SIMD4<Float>] {
            s.sky = Presets.skies.first { $0.name == sky }!
            let job = try Renderer.shared.get().job(s, width: 320, height: 200)
            try job.step()
            return (0..<64_000).map { job.pixel($0 % 320, $0 / 320) }
        }
        let clean = try colours("Moonlit")
        _ = try colours("Clear Noon")
        let after = try colours("Moonlit")
        XCTAssertLessThan(zip(clean, after).map { simd_reduce_max(abs($0 - $1)) }.max()!, 0.01)
    }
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
            // compiling in the background would slow down a small machine while it measures
            let features = GPUScene(s, selection: [], cache: .init()).features
            Programs.queue.sync { renderer.programs.compile(features) }
            let job = try renderer.job(s, width: 640, height: 360)
            try job.step()
            try job.step()
            print("longest \(name) \(job.longest) s, two passes \(job.seconds) s")
            XCTAssertLessThan(job.longest, 0.06, name)
        }
    }
    func testInterruptedWorkIsSentAgain() throws {
        let job = try Renderer.shared.get().job(Scene.starter(), width: 200, height: 120)
        var submissions = 0
        job.interrupt = {
            submissions += 1
            return submissions % 2 == 1  // each one works the second time, the last one too
        }
        for _ in 0..<3 { try job.step() }
        XCTAssertGreaterThan(submissions, 10)
        XCTAssertEqual(job.sample, 3)
        let samples = (0..<120).flatMap { y in (0..<200).map { x in job.pixel(x, y).w } }
        XCTAssertGreaterThanOrEqual(samples.min()!, 3, "no pixel is missing")
    }
    func testRepeatedWorkDoesNotChangeTheColour() throws {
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
        let job = try Renderer.shared.get().job(Scene.starter(), width: 32, height: 32, block: 16)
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
