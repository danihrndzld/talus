import XCTest

@testable import TalusCore

final class TerrainToolTests: XCTestCase {
    /// Four heights are enough for the tools that look at one height at a time.
    private func afterTool(_ tool: TerrainTool, amount: Float = 0.5, mask: [Float]? = nil) -> [Float] {
        var sut = Terrain(n: 2, h: [0.1, 0.4, 0.6, 0.9])
        sut.apply(tool, amount: amount, mask: mask)
        return sut.h
    }
    /// 0 everywhere except one full-height sample in the middle.
    private func spike(_ n: Int = 5) -> Terrain {
        var t = Terrain.flat(n)
        t.h[n * n / 2] = 1
        return t
    }

    func testHeightToolsChangeEachHeight() {
        let expected: [(TerrainTool, [Float])] = [
            (.invert, [0.9, 0.6, 0.4, 0.1]),
            (.flatten, [0, 0, 0, 0]),
            (.raise, [0.3, 0.6, 0.8, 1]),
            (.lower, [0, 0.2, 0.4, 0.7]),
            (.contrast, [0, 0.34, 0.66, 1]),
            (.dampen, [0.34, 0.46, 0.54, 0.66]),
            (.equalize, [0.25, 0.5, 0.75, 1]),
            (.posterize, [0, 0.375, 0.5, 0.875]),
            (.sawtooth, [0.3, 0.2, 0.8, 0.7]),
            (.plateaus, [0.010125, 0.33333, 0.510125, 0.83333]),
        ]
        for (tool, heights) in expected { assertNear(afterTool(tool), heights, tool.rawValue) }
    }
    func testAmountMixesTheToolIn() { assertNear(afterTool(.raise, amount: 0.25), [0.2, 0.5, 0.7, 1]) }
    func testMaskLimitsTheToolToTheSelection() {
        assertNear(afterTool(.lower, mask: [0, 1, 0.5, 0]), [0.1, 0.2, 0.5, 0.9])
    }
    func testClearIgnoresTheAmount() { assertNear(afterTool(.flatten, amount: 0.1), [0, 0, 0, 0]) }

    func testEveryToolChangesTheLandAndStaysInRange() {
        let land = Terrain.make(.mountains, n: 48, seed: 2)
        for tool in TerrainTool.allCases {
            var sut = land
            sut.apply(tool, seed: 3)
            XCTAssertTrue(sut.h.allSatisfy { (0...1).contains($0) }, tool.rawValue)
            XCTAssertNotEqual(sut.h, land.h, tool.rawValue)
        }
    }
    func testEdgeToolsBringTheBorderDownAndKeepTheMiddle() {
        for tool in [TerrainTool.squareEdges, .roundEdges, .gaussianEdges] {
            var sut = Terrain(n: 9, h: [Float](repeating: 0.8, count: 81))
            sut.apply(tool)
            XCTAssertEqual(sut.h[4], 0, accuracy: 1e-5, tool.rawValue)
            XCTAssertEqual(sut.h[40], 0.8, accuracy: 1e-5, tool.rawValue)
        }
    }
    func testRaiseEdgesBuildsAWallAndKeepsTheMiddle() {
        var sut = Terrain.flat(9)
        sut.apply(.raiseEdges)
        XCTAssertEqual([sut.h[4], sut.h[40]], [1, 0])
    }
    func testMosaicGivesEachBlockTheHeightOfItsMiddle() {
        var sut = Terrain(n: 4, h: (0..<16).map { Float($0) / 16 })
        sut.apply(.mosaic)
        assertNear(Array(sut.h[0..<8]), [5, 5, 7, 7, 5, 5, 7, 7].map { $0 / 16 })
    }
    func testSmoothSpreadsASpike() {
        var sut = spike()
        sut.apply(.smooth)
        XCTAssertLessThan(sut.h[12], 0.2)
        XCTAssertGreaterThan(sut.h[11], 0.05)
    }
    func testSlumpMovesASteepPeakDownToItsSides() {
        var sut = spike()
        sut.apply(.thermal)
        XCTAssertLessThan(sut.h[12], 0.5)
        XCTAssertGreaterThan(sut.h[11], 0.1)
        XCTAssertEqual(sut.h[11], sut.h[17], accuracy: 1e-5, "all sides get the same")
    }
    func testSlumpLeavesGentleSlopesAlone() {
        let gentle = Terrain(n: 5, h: (0..<25).map { Float($0 % 5) * 0.2 })
        var sut = gentle
        sut.apply(.thermal)
        XCTAssertEqual(sut.h, gentle.h)
    }
    func testRainCarriesSoilFromTheTopToTheValley() {
        var sut = Terrain(n: 32, h: (0..<1024).map { 1 - Float($0 % 32) / 31 })
        sut.apply(.erode, seed: 4)
        XCTAssertLessThan(sut.h[16 * 32 + 3], 1 - 3.0 / 31, "the slope loses soil")
        XCTAssertEqual(sut.h.count, 1024)
    }
    func testTheSameSeedGivesTheSameNoise() {
        var first = Terrain.flat(16), second = Terrain.flat(16)
        first.apply(.basicNoise, seed: 5)
        second.apply(.basicNoise, seed: 5)
        XCTAssertEqual(first.h, second.h)
    }
}
