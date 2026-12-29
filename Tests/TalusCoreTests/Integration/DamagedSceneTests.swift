import XCTest

@testable import TalusCore

/// Scene files come from anyone. A wrong number in one may look odd or be refused, but it must not stop the program.
final class DamagedSceneTests: XCTestCase {
    func testOutOfRangeSettingsReturnToTheirLimits() throws {
        var damaged = Scene.starter()
        damaged.timeline.duration = 1e38
        damaged.timeline.fps = 0
        damaged.render.width = -5
        damaged.render.height = 1_000_000
        damaged.render.samples = 0
        damaged.savedCameras = []

        let s = try Scene.load(damaged.data())

        XCTAssertEqual(s.timeline.duration, 3600)
        XCTAssertEqual(s.timeline.fps, 1)
        XCTAssertEqual(s.render.width, 1)
        XCTAssertEqual(s.render.height, 16384)
        XCTAssertEqual(s.render.samples, 1)
        XCTAssertEqual(s.savedCameras.count, 4)
    }
    func testAMaterialWithoutItsFifteenChannelsIsRefused() throws {
        var damaged = Scene.starter()
        damaged.objects[0].material.sources = []
        let file = try damaged.data()

        XCTAssertThrowsError(try Scene.load(file))
    }
    func testNoSingleWrongValueStopsTheProgram() throws {
        let file = try Self.sceneWithEveryKindOfValue().data()
        let places = try JSONPlace.all(in: file)

        let prepared = try places.reduce(0) { try $0 + Self.prepare($1.damagedCopies(of: file)) }

        XCTAssertGreaterThan(places.count, 200)
        XCTAssertGreaterThan(prepared, places.count, "most damaged files must still open")
    }

    // MARK: helpers
    private static func sceneWithEveryKindOfValue() -> Scene {
        var s = Scene.starter(), land = Object(.terrain), lamp = Object(.light), path = Object(.path)
        land.terrain = .flat(4)
        land.material = Presets.materials[1].items[1]
        land.followPath = path.id
        path.points = [.zero, V3(1, 2, 3)]
        path.closed = true
        lamp.light = Light()
        lamp.light!.gel = Texture()
        s.objects += [land, lamp, path]
        s.pictures = [Picture(name: "empty", png: Data())]
        s.key(.transform, land.id, at: 1)
        s.key(.transform, land.id, at: 2)
        return s
    }
    /// Opens every copy, plays it, and gets it ready for the GPU. Returns how many opened.
    private static func prepare(_ files: [Data]) -> Int {
        files.compactMap { try? Scene.load($0).at(1.5) }.map { s in
            let pass = Pass(
                view: View(s.camera), width: 4, height: 4, sample: 0, mode: .beauty, time: 1,
                options: RenderOptions(s.render), block: 1)
            return GPUScene(s, selection: [], cache: GPUScene.Cache()).uniforms(pass).count
        }.count
    }
}
/// One number or list in a JSON file.
private struct JSONPlace {
    let path: [Any], isList: Bool
    /// Every place, but only the first of places with the same name, such as the fifteen channels of a material.
    static func all(in file: Data) throws -> [JSONPlace] {
        var out: [JSONPlace] = [], known = Set<String>()
        func visit(_ x: Any, _ path: [Any]) {
            let name = path.map { $0 as? String ?? "#" }.joined(separator: ".")
            if x is NSNumber || x is NSArray, known.insert(name).inserted {
                out.append(JSONPlace(path: path, isList: x is NSArray))
            }
            (x as? NSDictionary)?.forEach { visit($0.value, path + [$0.key]) }
            (x as? NSArray)?.enumerated().forEach { visit($0.element, path + [$0.offset]) }
        }
        visit(try JSONSerialization.jsonObject(with: file), [])
        return out
    }
    func damagedCopies(of file: Data) throws -> [Data] {
        let wrong: [Any] = isList ? [[Any]()] : [-1, 1_000_000, Int.max, -1e38, 1e38]
        return try wrong.map { value in
            let root = try JSONSerialization.jsonObject(with: file, options: .mutableContainers)
            let owner = path.dropLast().reduce(root) { x, k in
                (x as? NSDictionary)?[k] ?? (x as! NSArray)[k as! Int]
            }
            (owner as? NSMutableDictionary)?.setValue(value, forKey: path.last as? String ?? "")
            if let list = owner as? NSMutableArray { list[path.last as! Int] = value }
            return try JSONSerialization.data(withJSONObject: root)
        }
    }
}
