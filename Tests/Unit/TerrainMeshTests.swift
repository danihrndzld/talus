import XCTest
import simd

@testable import TalusCore

final class TerrainMeshTests: XCTestCase {
    /// Edges that only one triangle uses, without the ones on the border of the unit square.
    private func openEdgesInside(_ m: Mesh) -> Int {
        var uses: [Set<UInt32>: Int] = [:]
        for t in stride(from: 0, to: m.triangles.count, by: 3) {
            for e in 0..<3 { uses[[m.triangles[t + e], m.triangles[t + (e + 1) % 3]], default: 0] += 1 }
        }
        func onBorder(_ i: UInt32) -> Bool { max(abs(m.positions[Int(i)].x), abs(m.positions[Int(i)].z)) > 0.4999 }
        return uses.filter { $0.value == 1 && !$0.key.allSatisfy(onBorder) }.count
    }
    func testAFullMeshHasTwoTrianglesPerCell() {
        let m = Terrain(n: 3, h: [0, 0, 0, 0, 1, 0, 0, 0, 0]).mesh(grid: 3)
        XCTAssertEqual(m.triangles.count, 4 * 2 * 3)
        XCTAssertEqual(m.positions.filter { $0.y > -0.5 }, [V3(0, 0.5, 0)], "the peak is in the middle, at the top")
    }
    func testTrianglesFaceUp() {
        let m = Terrain.flat(3).mesh(grid: 3)
        XCTAssertEqual(m.normals, [V3](repeating: V3(0, 1, 0), count: 9))
    }
    func testFlatLandNeedsFewTriangles() {
        let m = Terrain.flat(33).mesh(grid: 33, error: 0.01)
        XCTAssertEqual(m.triangles.count, 4 * 64 * 3, "four patches of 16 cells, each with 64 border vertices")
    }
    /// Land as high as x times z, which one patch can follow exactly.
    private var twisted: Terrain {
        Terrain(n: 33, h: (0..<33 * 33).map { Float($0 % 33) / 32 * Float($0 / 33) / 32 })
    }
    func testEvenSlopesNeedFewTriangles() {
        XCTAssertEqual(twisted.mesh(grid: 33, error: 0.01).triangles.count, 4 * 64 * 3)
    }
    func testPatchesCoverTheWholeSquareOnce() { assertCoversTheSquare(twisted.mesh(grid: 33, error: 0.01)) }
    func testPatchesThatDoNotFitTheGridStillEndAtItsEdge() {
        assertCoversTheSquare(twisted.mesh(grid: 22, error: 0.01))
        assertCoversTheSquare(twisted.mesh(grid: 22))
    }
    private func assertCoversTheSquare(_ m: Mesh, line: UInt = #line) {
        let areas = stride(from: 0, to: m.triangles.count, by: 3).map { t -> Float in
            let p = (0..<3).map { m.positions[Int(m.triangles[t + $0])] }
            return cross(p[1] - p[0], p[2] - p[0]).y / 2
        }
        XCTAssertGreaterThan(areas.min()!, 0, "every triangle faces up", line: line)
        XCTAssertEqual(areas.reduce(0, +), 1, accuracy: 1e-4, line: line)
    }
    func testPatchesOfDifferentSizeLeaveNoCracks() {
        let m = Terrain.make(.mesas, n: 65, seed: 5).mesh(grid: 65, error: 0.02)
        XCTAssertLessThan(m.triangles.count, 64 * 64 * 6)
        XCTAssertEqual(openEdgesInside(m), 0)
    }
    func testClippedLandIsLeftOut() {
        var sut = Terrain(n: 3, h: [0, 0, 0.6, 0, 0, 0.6, 0, 0, 0.6])
        sut.clipLow = 0.5
        XCTAssertEqual(sut.mesh(grid: 3).triangles.count, 2 * 6, "only the cells that reach the high side stay")
    }
}
