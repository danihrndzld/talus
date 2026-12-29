import XCTest
import simd

@testable import TalusCore

func assertNear(_ a: V3?, _ b: V3, _ gap: Float = 1e-3, file: StaticString = #filePath, line: UInt = #line) {
    guard let a else { return XCTFail("nothing, instead of \(b)", file: file, line: line) }
    XCTAssertLessThan(length(a - b), gap, "\(a) is not near \(b)", file: file, line: line)
}
func assertNear(_ a: [Float], _ b: [Float], _ m: String = "", file: StaticString = #filePath, line: UInt = #line) {
    let gap = zip(a, b).map { abs($0 - $1) }.max() ?? 0
    XCTAssertTrue(a.count == b.count && gap < 1e-4, "\(m) \(a) is not near \(b)", file: file, line: line)
}
