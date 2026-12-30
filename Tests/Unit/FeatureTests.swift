import XCTest

@testable import TalusCore

/// What the ray tracer leaves out of its programs. A part that is missing here would be missing in the picture.
final class FeatureTests: XCTestCase {
    /// A scene with nothing but a sky without clouds, stars or haze.
    private func scene(_ objects: Object...) -> Scene {
        var s = Scene()
        s.sky.cumulus = false
        s.sky.stratus = false
        s.sky.v.stars = 0
        s.objects = objects
        return s
    }
    private func parts(_ s: Scene) -> UInt32 { GPUScene(s, selection: [], cache: .init()).features.parts }
    private func cube(_ f: (inout Material) -> Void) -> Object {
        var o = Object(.cube)
        o.material = Material("test", f)
        return o
    }
    private func assertPart(
        _ p: Features.Part, _ s: Scene, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertNotEqual(parts(s) & p.rawValue, 0, "\(p) is missing", file: file, line: line)
    }

    func testAPlainSceneNeedsNoSpecialParts() {
        XCTAssertEqual(parts(scene(cube { _ in })), 0)
    }
    func testOnlyTheShapesOfTheSceneCount() {
        let f = GPUScene(scene(Object(.sphere), Object(.cone)), selection: [], cache: .init()).features
        XCTAssertEqual(f.shapes, 0b100001, "the sphere has number 0 and the cone number 5")
    }
    func testMaterialsBringTheirParts() {
        assertPart(.clear, scene(cube { $0.v.transparency = 0.5 }))
        assertPart(.volumes, scene(cube { $0.volume = true }))
        assertPart(.modes, scene(cube { $0.mode = 2 }))
        assertPart(.textures, scene(cube { $0.use(0, Texture("t", [TexComponent()]), [.diffuseColor]) }))
        assertPart(
            .bump,
            scene(
                cube {
                    $0.v.bump = 1
                    $0.use(0, Texture("t", [TexComponent()]), [.bump])
                }))
        assertPart(.layers, scene(cube { $0.use(0, Texture("t", [TexComponent(), TexComponent()]), [.diffuseColor]) }))
    }
    func testOnlyTexturesThatChangeTheLightThroughGlassCountForShadows() {
        func glass(_ channel: Channel) -> UInt32 {
            parts(
                scene(
                    cube {
                        $0.v.transparency = 0.5
                        $0.use(1, Texture(), [channel])
                    }))
        }
        XCTAssertNotEqual(glass(.transparency), glass(.diffuseColor))
        XCTAssertEqual(glass(.transparentColor), glass(.transparency))
        XCTAssertEqual(glass(.density), glass(.transparency))
    }
    func testOnlyAShortListOfSeparateGlassObjectsCanSkipTheTree() {
        func glass(_ x: Float) -> Object {
            var o = cube { $0.v.transparency = 0.5 }
            o.xf.pos.x = x
            return o
        }
        var s = scene(glass(0), glass(40))
        let short = parts(s)
        XCTAssertNotEqual(parts(scene(glass(0), glass(0))), short, "the tree breaks ties")
        s.objects += (2...8).map { glass(Float($0 * 40)) }
        XCTAssertNotEqual(parts(s), short)
    }
    func testLightsBringTheirParts() {
        var lamp = Object(.light)
        lamp.light = Light()
        assertPart(.lights, scene(lamp))
        lamp.light!.v.visible = 1
        assertPart(.beams, scene(lamp))
        lamp.light!.gel = Texture("t", [TexComponent()])
        assertPart(.gels, scene(lamp))
    }
    func testTheSkyBringsItsParts() {
        func sky(_ f: (inout Sky) -> Void) -> Scene {
            var s = scene()
            f(&s.sky)
            return s
        }
        assertPart(.cumulus, sky { $0.cumulus = true })
        assertPart(.stratus, sky { $0.stratus = true })
        assertPart(.cloudTextures, sky { $0.cumulusTexture = Texture("t", [TexComponent()]) })
        assertPart(.night, sky { $0.v.stars = 1 })
        assertPart(.night, sky { $0.v.comets = 1 })
        assertPart(.ring, sky { $0.v.ring = 1 })
        assertPart(.rainbow, sky { $0.v.rainbow = 1 })
        assertPart(.fog, sky { $0.v.fogAmount = 1 })
        assertPart(.hazySun, sky { $0.volumetricWorld = true })
    }
    func testTerrainsBringTheirParts() {
        var land = Object(.terrain)
        land.terrain = .flat(5)
        land.terrain!.lattice = true
        assertPart(.lattices, scene(land))
        land.terrain!.lattice = false
        land.terrain!.solid = true
        assertPart(.walls, scene(land))
    }

    // MARK: the order of the kernels
    private func names(_ f: Features, _ lights: [Int32], onlySeen: Bool = false) -> [String] {
        Kernel.order(f, lights: lights, onlySeen: onlySeen).map { "\($0.0) \($0.light)" }
    }
    func testAPlainSceneRunsOnlyTheKernelsItNeeds() {
        XCTAssertEqual(
            names(Features(), [-2]), ["aim 0", "trace 0", "outside 0", "paint 0", "lamp -2", "shadow -2"])
    }
    func testEveryLightHasItsOwnShadows() {
        var clear = Features()
        clear.add(.clear, when: true)
        XCTAssertEqual(
            names(clear, [-1, 0]).suffix(6), ["lamp -1", "shadow -1", "tint -1", "lamp 0", "shadow 0", "tint 0"])
    }
    func testMasksOnlyLookForTheFirstObject() {
        XCTAssertEqual(names(.all, [-2, 0], onlySeen: true), ["aim 0", "trace 0"])
    }
    func testNoTwoListsShareAPlace() {
        let perLight = (Int32(-2)..<2).flatMap { light in
            [Kernel.shadow.list(light)!] + (0..<6).map { Kernel.tint.list(light)! + $0 }
        }
        XCTAssertEqual(perLight, Array(5..<33))
        XCTAssertEqual(Kernel.lists(lights: 2), 33)
    }

    // MARK: light and shadow
    private func shining(altitude: Float, on: Bool = true) -> [Int32] {
        var s = scene(), lamp = Object(.light)
        lamp.light = Light()
        s.objects = [lamp]
        s.sky.v.altitude = altitude
        s.sky.sunOn = on
        return GPUScene(s, selection: [], cache: .init()).shining
    }
    func testTheSunShinesByDayAndTheMoonByNight() {
        XCTAssertEqual(shining(altitude: 30), [-2, 0])
        XCTAssertEqual(shining(altitude: -30), [-1, 0])
        XCTAssertEqual(shining(altitude: 30, on: false), [0])
    }
    func testOnlyAMaterialThatNeverLetsLightThroughStopsIt() {
        XCTAssertTrue(Material().blocksLight)
        XCTAssertFalse(Material("glass") { $0.v.transparency = 0.1 }.blocksLight)
        XCTAssertFalse(Material("cloud") { $0.volume = true }.blocksLight)
        XCTAssertFalse(Material("no shadow") { $0.castShadows = false }.blocksLight)
        XCTAssertFalse(Material("leaf") { $0.use(1, Texture(), [.transparency]) }.blocksLight)
        XCTAssertTrue(Material("stone") { $0.use(1, Texture(), [.diffuseColor]) }.blocksLight)
    }
}
