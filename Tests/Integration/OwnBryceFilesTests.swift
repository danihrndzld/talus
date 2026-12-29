import XCTest

@testable import TalusCore

/// Runs only when TALUS_LEGACY points at a folder with the user's own Bryce files.
final class OwnBryceFilesTests: XCTestCase {
    private struct Result { let error: String?, objects: Int, named: Int, matching: Int }

    func testEveryFileOpensAndItsDefaultNamesMatchItsShapes() throws {
        guard let root = ProcessInfo.processInfo.environment["TALUS_LEGACY"] else {
            throw XCTSkip("set TALUS_LEGACY to test Bryce files")
        }
        let all = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil)!
        let files = all.compactMap { $0 as? URL }.filter {
            ["br4", "obp", "mat"].contains($0.pathExtension.lowercased())
        }

        let lock = NSLock()
        var results: [Result] = []
        DispatchQueue.concurrentPerform(iterations: files.count) { k in
            let r = Self.open(files[k])
            lock.withLock { results.append(r) }
        }

        let named = results.map(\.named).reduce(0, +), matching = results.map(\.matching).reduce(0, +)
        print("own files \(files.count), objects \(results.map(\.objects).reduce(0, +)), names \(matching) of \(named)")
        XCTAssertEqual(results.compactMap(\.error), [])
        XCTAssertGreaterThan(Double(matching), Double(named) * 0.95)
    }
    private static func open(_ url: URL) -> Result {
        do {
            let s = try LegacyImport(Data(contentsOf: url)).scene
            _ = try Scene.load(s.data())
            let empty = s.objects.isEmpty && url.pathExtension.lowercased() != "mat"
            let shapes: [Kind] = [.sphere, .cylinder, .cone, .pyramid, .torus]
            let named = s.objects.filter { o in
                o.kind != .light && shapes.contains { o.name.hasPrefix($0.rawValue.capitalized + " ") }
            }
            let matching = named.filter { $0.name.hasPrefix($0.kind.rawValue.capitalized) }
            return Result(
                error: empty ? "\(url.lastPathComponent) is empty" : nil, objects: s.objects.count,
                named: named.count, matching: matching.count)
        } catch {
            return Result(
                error: "\(url.lastPathComponent): \(error.localizedDescription)", objects: 0, named: 0, matching: 0)
        }
    }
}
