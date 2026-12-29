import XCTest

@testable import TalusCore

final class BrushTests: XCTestCase {
    /// Paints once in the middle of 5 × 5 samples with a brush that reaches the middle sample and its four sides.
    private func dab(
        _ mode: Terrain.PaintMode, on h: [Float] = [Float](repeating: 0.5, count: 25), at p: SIMD2<Float> = [0.5, 0.5],
        flow: Float = 1, softness: Float = 0, original: [Float]? = nil
    ) -> [Float] {
        var sut = Terrain(n: 5, h: h)
        sut.paint(at: p, radius: 0.3, softness: softness, flow: flow, level: 0.9, mode: mode, original: original)
        return sut.h
    }
    /// 0.5 everywhere, with a peak in the middle.
    private var peak: [Float] { (0..<25).map { $0 == 12 ? 0.9 : 0.5 } }

    func testRaiseLiftsTheGroundUnderTheBrush() { XCTAssertEqual(dab(.raise)[12], 0.56, accuracy: 1e-5) }
    func testLowerPressesTheGroundUnderTheBrush() { XCTAssertEqual(dab(.lower)[12], 0.44, accuracy: 1e-5) }
    func testLevelBringsTheGroundToTheChosenHeight() { XCTAssertEqual(dab(.level)[12], 0.9, accuracy: 1e-5) }
    func testSmoothBringsAPeakToTheHeightAroundIt() {
        XCTAssertEqual(dab(.smooth, on: peak)[12], 0.5, accuracy: 1e-5)
    }
    func testErodeMovesTowardsTheLowestNeighbour() {
        XCTAssertEqual(dab(.erode, on: peak)[12], 0.62, accuracy: 1e-5)
    }
    func testSmoothUsesTheFourSides() {
        var h = [Float](repeating: 0.5, count: 25)
        (h[7], h[11], h[13], h[17]) = (0.1, 0.2, 0.3, 0.6)
        XCTAssertEqual(dab(.smooth, on: h)[12], 0.3, accuracy: 1e-5)
    }
    func testErodeFindsTheLowestGroundOnEverySide() {
        for side in [7, 11, 13, 17] {
            var h = [Float](repeating: 0.5, count: 25)
            h[side] = 0.1
            XCTAssertEqual(dab(.erode, on: h)[12], 0.22, accuracy: 1e-5, "sample \(side)")
        }
    }
    func testNoiseChangesTheGroundALittle() {
        let new = dab(.noise)[12]
        XCTAssertNotEqual(new, 0.5)
        XCTAssertEqual(new, 0.5, accuracy: 0.04)
    }
    func testRestoreBringsTheOldGroundBack() {
        XCTAssertEqual(dab(.unpaint, original: peak)[12], 0.9, accuracy: 1e-5)
    }
    func testRestoreWithoutAnOldGroundOfThatSizeChangesNothing() {
        XCTAssertEqual(dab(.unpaint, original: [1, 1, 1, 1])[12], 0.5)
    }
    func testFlowMakesTheBrushWeaker() { XCTAssertEqual(dab(.raise, flow: 0.5)[12], 0.53, accuracy: 1e-5) }
    func testASoftBrushIsWeakerAwayFromItsMiddle() {
        let h = dab(.raise, softness: 1)
        XCTAssertEqual(h[12], 0.56, accuracy: 1e-5)
        XCTAssertEqual(h[11], 0.51, accuracy: 1e-5, "one sample away on a brush of 1.2 samples leaves a sixth")
    }
    func testAHalfSoftBrushFadesOnlyInItsOuterHalf() {
        XCTAssertEqual(dab(.raise, softness: 0.5)[11], 0.52, accuracy: 1e-5, "a sixth from the edge is a third of 0.5")
    }
    func testABrushWithoutASizeStillReachesOneSampleAway() {
        var sut = Terrain(n: 5, h: [Float](repeating: 0.5, count: 25))
        sut.paint(at: [0.5, 0.45], radius: 0, softness: 0, flow: 1, level: 0, mode: .raise)
        XCTAssertEqual(sut.h.filter { $0 > 0.5 }.count, 2)
    }
    func testOnlyTheGroundUnderTheBrushChanges() {
        let changed = dab(.raise).enumerated().filter { $0.element != 0.5 }.map(\.offset)
        XCTAssertEqual(changed, [7, 11, 12, 13, 17])
    }
    func testABrushOnTheCornerPaintsThePartInside() {
        let changed = dab(.raise, at: [1, 1]).enumerated().filter { $0.element != 0.5 }.map(\.offset)
        XCTAssertEqual(changed, [19, 23, 24])
    }
    func testABrushOutsideTheTerrainPaintsNothing() {
        for p in [SIMD2<Float>(9, 9), SIMD2(-9, 0.5), SIMD2(0.5, 9)] {
            XCTAssertEqual(dab(.raise, at: p), [Float](repeating: 0.5, count: 25))
        }
    }
    func testHeightsStayInRange() {
        XCTAssertEqual(dab(.raise, on: [Float](repeating: 0.99, count: 25))[12], 1)
        XCTAssertEqual(dab(.lower, on: [Float](repeating: 0.01, count: 25))[12], 0)
    }
}
