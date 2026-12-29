import XCTest

@testable import TalusCore

/// One point of the screen is 0.1 units here, so a place catches from 0.8 units away and lets go after 2.4.
final class MagnetTests: XCTestCase {
    private typealias Contact = Magnet.Contact
    private let ground = Contact("ground", -10, stops: true), table = Contact("table", -4)

    private func drag(_ to: [Float], _ c: [Contact]) -> [Float] {
        var m = Magnet(c)
        return to.map { m.move($0, c, point: 0.1).at }
    }

    func testFarFromEverythingItGoesWhereItIsPulled() {
        XCTAssertEqual(drag([-5], [ground]), [-5])
    }
    func testItJumpsTheLastBitToWhatItComesNear() {
        XCTAssertEqual(drag([-9.1, -9.3], [ground]), [-9.1, -10])
    }
    func testItHoldsUntilItIsPulledWellAway() {
        XCTAssertEqual(drag([-10, -8, -7.5], [ground]), [-10, -10, -7.5])
    }
    func testNothingPushesItThroughTheGround() {
        XCTAssertEqual(drag([-9.3, -60], [ground]), [-10, -10])
    }
    func testOneFastMoveDoesNotJumpOverTheGround() {
        XCTAssertEqual(drag([-40], [table, ground]), [-10])
    }
    func testATableHoldsAndThenLetsItThrough() {
        XCTAssertEqual(drag([-5, -6.3, -6.5], [table]), [-4, -4, -6.5])
    }
    func testAFastMovePassesATable() {
        XCTAssertEqual(drag([-40], [table]), [-40])
    }
    func testItDoesNotStickToWhatItLeaves() {
        XCTAssertEqual(drag([-0.1], [Contact("ground", 0.5, stops: true)]), [-0.1])
    }
    func testWhatRestsAtTheStartHoldsToo() {
        XCTAssertEqual(drag([2, 2.5], [Contact("ground", 0, stops: true)]), [0, 2.5])
    }
    func testLandThatRisesCarriesIt() {
        var m = Magnet([Contact("land", -6, stops: true)])
        XCTAssertEqual(m.move(0, [Contact("land", -1, stops: true)], point: 0.1).at, 0)
        XCTAssertEqual(m.move(0, [Contact("land", 3, stops: true)], point: 0.1).at, 3)
    }
    func testAPlaceThatIsGoneLetsGo() {
        var m = Magnet([Contact("table", 0)])
        XCTAssertEqual(m.move(1, [ground], point: 0.1).at, 1)
        XCTAssertNil(m.held)
    }
    func testTheHighestOfTwoStopsWins() {
        XCTAssertEqual(drag([-40], [ground, Contact("rock", -7, stops: true)]), [-7])
    }
    func testTheFirstPlaceOnTheWayWins() {
        XCTAssertEqual(drag([-5], [Contact("far", -4.8), Contact("near", -4.5)]), [-4.5])
    }

    func testFreePassesEverything() {
        var m = Magnet([ground])
        _ = m.move(-10, [ground], point: 0.1)
        XCTAssertEqual(m.move(-12, [ground], point: 0.1, free: true).at, -12)
        XCTAssertNil(m.held)
        XCTAssertEqual(m.move(-12.1, [ground], point: 0.1).at, -12.1, "it stays below when the key comes up")
    }

    func testItTapsOnceForEachCatch() {
        var m = Magnet([ground])
        let taps = [-5, -10, -8, -60, -7, -10].map { m.move($0, [ground], point: 0.1).caught }
        XCTAssertEqual(taps, [false, true, false, false, false, true])
    }
    func testWhatRestsAtTheStartDoesNotTap() {
        var m = Magnet([Contact("ground", 0, stops: true)])
        XCTAssertFalse(m.move(0.5, [Contact("ground", 0, stops: true)], point: 0.1).caught)
    }
    func testWithoutAStartItCatchesAtOnce() {
        var m = Magnet(grab: 5, keep: 10)
        let hit = m.move(103, [Contact("key", 100)], point: 1)
        XCTAssertEqual(hit.at, 100)
        XCTAssertTrue(hit.caught)
    }
}
