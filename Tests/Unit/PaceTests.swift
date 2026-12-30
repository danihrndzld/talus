import XCTest

@testable import TalusCore

final class PaceTests: XCTestCase {
    func testAQuickSubmissionAllowsTwiceTheRounds() {
        var sut = Pace()
        sut.took(0.001, rounds: 2, paths: 131_072)
        XCTAssertEqual(sut.rounds, 4)
    }
    func testASlowSubmissionLeavesTheRoundsThatFit() {
        var sut = Pace()
        sut.took(0.016, rounds: 8, paths: 131_072)
        XCTAssertEqual(sut.rounds, 4, "8 rounds in 16 ms are 4 in the 8 ms that one may take")
    }
    func testTheRoundsStayBetweenOneAndSixtyFour() {
        var sut = Pace()
        sut.took(3, rounds: 2, paths: 131_072)
        XCTAssertEqual(sut.rounds, 1)
        sut.took(0, rounds: 60, paths: 131_072)
        XCTAssertEqual(sut.rounds, 64)
    }
    func testFastSkyCannotQueueMoreThanTwoFullRoundsOfTerrain() {
        var sut = Pace()
        sut.took(0.001, rounds: 4, paths: Pace.most)
        XCTAssertEqual(sut.rounds(for: Pace.most), 2)
        XCTAssertEqual(sut.rounds(for: Pace.most / 2), 4)
        XCTAssertEqual(sut.rounds(for: Pace.most / 4), 8)
    }
    func testAStoppedSubmissionShrinksTheRoundsFirstAndThenThePaths() {
        var sut = Pace()
        sut.took(0.001, rounds: 1, paths: 131_072)
        sut.stopped()
        XCTAssertEqual([sut.rounds, sut.paths], [1, 131_072])
        sut.stopped()
        XCTAssertEqual([sut.rounds, sut.paths], [1, 65_536])
    }
    func testARoundThatIsTooSlowByItselfHalvesThePathsOnce() {
        var sut = Pace()
        sut.took(0.015, rounds: 1, paths: 131_072)
        XCTAssertEqual(sut.paths, 131_072)
        sut.took(0.017, rounds: 1, paths: 131_072)
        XCTAssertEqual(sut.paths, 65_536, "twice the 8 ms that a submission may take")
        sut.took(0.017, rounds: 1, paths: 131_072)
        XCTAssertEqual(sut.paths, 65_536, "half of the paths take 8.5 ms, which is short enough")
    }
    func testAVolumeStartsWithFewPathsAndGetsMoreWhileTwiceAsManyFit() {
        var sut = Pace(steps: true)
        XCTAssertEqual(sut.paths, 2048)
        sut.took(0.004, rounds: 1, paths: 2048)
        XCTAssertEqual([sut.rounds, sut.paths], [1, 4096], "a round of 4096 paths takes the 8 ms")
        sut.took(0.001, rounds: 1, paths: 2048)
        XCTAssertEqual(sut.paths, 4096, "this submission still had the old number, so it says little about the new one")
        sut.took(0.0041, rounds: 1, paths: 4096)
        XCTAssertEqual(sut.paths, 4096, "8192 paths would take 8.2 ms")
    }
    func testAVolumeGetsAQuarterOfThePathsAtMost() {
        var sut = Pace(steps: true)
        for _ in 0..<10 { sut.took(0.001, rounds: 1, paths: sut.paths) }
        XCTAssertEqual(sut.paths, 32_768)
    }
    func testSomePathsAreAlwaysLeft() {
        var sut = Pace()
        for _ in 0..<20 { sut.stopped() }
        XCTAssertEqual(sut.paths, 1024)
    }
}
