import XCTest

@testable import TalusCore

final class TerrainTests: XCTestCase {
    func testNewLandReachesFromTheGroundToItsTop() {
        let top: [LandForm: Float] = [.hills: 0.5, .dunes: 0.5]
        for form in LandForm.allCases {
            let sut = Terrain.make(form, n: 48, seed: 7)
            XCTAssertEqual(sut.h.min()!, 0, accuracy: 1e-5, form.rawValue)
            XCTAssertEqual(sut.h.max()!, top[form] ?? 0.95, accuracy: 1e-5, form.rawValue)
        }
    }
    func testTheSeedDecidesTheLand() {
        for form in LandForm.allCases {
            let land = Terrain.make(form, n: 32, seed: 1)
            XCTAssertEqual(land, Terrain.make(form, n: 32, seed: 1), form.rawValue)
            XCTAssertNotEqual(land, Terrain.make(form, n: 32, seed: 2), form.rawValue)
        }
    }
    func testVolcanoHasAHoleInTheMiddle() {
        let sut = Terrain.make(.volcano, n: 65, seed: 3)
        XCTAssertLessThan(sut.sample(0.5, 0.5), sut.sample(0.6, 0.5))
    }
    func testHeightBetweenSamplesIsMixed() {
        let sut = Terrain(n: 2, h: [0, 1, 0.5, 0.5])
        XCTAssertEqual(sut.sample(0.25, 0), 0.25, accuracy: 1e-6)
        XCTAssertEqual(sut.sample(0.5, 0.5), 0.5, accuracy: 1e-6)
    }
    func testOutsideTheTerrainReadsItsEdge() {
        let sut = Terrain(n: 2, h: [0.1, 0.2, 0.3, 0.4])
        XCTAssertEqual([sut.sample(-3, -3), sut.sample(9, 9)], [0.1, 0.4])
    }
    func testResizingKeepsTheShape() {
        let sut = Terrain(n: 2, h: [0, 1, 0, 1]).resized(5)
        assertNear(Array(sut.h[0..<5]), [0, 0.25, 0.5, 0.75, 1])
    }
    func testFilterCurveRemapsHeights() {
        var sut = Terrain(n: 2, h: [0, 0.25, 0.5, 1])
        sut.filter([0, 1, 0], blend: 1)
        assertNear(sut.h, [0, 0.5, 1, 0])
    }
    func testFilterBlendKeepsPartOfTheOldHeight() {
        var sut = Terrain(n: 2, h: [0, 0.25, 0.5, 1])
        sut.filter([0, 1, 0], blend: 0.5)
        assertNear(sut.h, [0, 0.375, 0.75, 0.5])
    }
}
