import XCTest

@testable import TalusCore

final class FirstBlockTests: XCTestCase {
    func testAFastPassMakesTheNextOneFiner() {
        var sut = FirstBlock()
        sut.took(0.014)
        XCTAssertEqual(sut.side, 8)
    }
    func testAPassInTimeKeepsTheSize() {
        var sut = FirstBlock()
        sut.took(0.030)
        XCTAssertEqual(sut.side, 16)
    }
    func testASlowPassMakesTheNextOneCoarser() {
        var sut = FirstBlock()
        sut.took(0.006)
        sut.took(0.050)
        XCTAssertEqual(sut.side, 16)
    }
    func testAFastSceneShowsEveryPixelFromTheStart() {
        var sut = FirstBlock()
        for _ in 0..<9 { sut.took(0) }
        XCTAssertEqual(sut.side, 1)
    }
    func testTheBlocksNeverGrowPastSixteen() {
        var sut = FirstBlock()
        sut.took(1)
        XCTAssertEqual(sut.side, 16)
    }
}
