import XCTest

@testable import TalusCore

final class PaceTests: XCTestCase {
    func testAQuickSubmissionAllowsTwiceTheRounds() {
        var sut = Pace()
        sut.took(0.001, rounds: 2)
        XCTAssertEqual(sut.rounds, 4)
    }
    func testASlowSubmissionLeavesTheRoundsThatFit() {
        var sut = Pace()
        sut.took(0.016, rounds: 8)
        XCTAssertEqual(sut.rounds, 4, "8 rounds in 16 ms are 4 in the 8 ms that one may take")
    }
    func testTheRoundsStayBetweenOneAndSixtyFour() {
        var sut = Pace()
        sut.took(3, rounds: 2)
        XCTAssertEqual(sut.rounds, 1)
        sut.took(0, rounds: 60)
        XCTAssertEqual(sut.rounds, 64)
    }
    func testAStoppedSubmissionShrinksTheRoundsFirstAndThenThePaths() {
        var sut = Pace()
        sut.took(0.001, rounds: 1)
        sut.stopped()
        XCTAssertEqual([sut.rounds, sut.paths], [1, 131_072])
        sut.stopped()
        XCTAssertEqual([sut.rounds, sut.paths], [1, 65_536])
    }
    func testARoundThatIsTooSlowByItselfHalvesThePaths() {
        var sut = Pace()
        sut.took(0.015, rounds: 1)
        XCTAssertEqual(sut.paths, 131_072)
        sut.took(0.017, rounds: 1)
        XCTAssertEqual(sut.paths, 65_536, "twice the 8 ms that a submission may take")
    }
    func testAVolumeStartsWithAQuarterOfThePaths() {
        XCTAssertEqual(Pace(steps: true).paths, 32_768)
    }
    func testSomePathsAreAlwaysLeft() {
        var sut = Pace()
        for _ in 0..<20 { sut.stopped() }
        XCTAssertEqual(sut.paths, 1024)
    }
}
