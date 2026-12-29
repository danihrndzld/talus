import XCTest

@testable import TalusCore

final class BytesTests: XCTestCase {
    private let sut = Bytes(Data([1, 2, 3, 4, 0x41, 0x42, 0x43, 0x44]))

    func testBothByteOrders() {
        XCTAssertEqual([sut.little16(0), sut.big16(0)], [0x0201, 0x0102])
        XCTAssertEqual([sut.little32(0), sut.big32(0)], [0x0403_0201, 0x0102_0304])
    }
    func testTheLastValueCanBeRead() {
        XCTAssertEqual([sut.little16(6), sut.big16(6)], [0x4443, 0x4344])
        XCTAssertEqual(sut.tag(4), "ABCD")
    }
    func testPastTheEndThereIsNothing() {
        XCTAssertEqual([sut.little16(7), sut.big16(7), sut.little32(8), sut.big32(8)], [0, 0, 0, 0])
        XCTAssertEqual(sut.tag(5), "")
    }
    func testAFileWithPolygonsGivesTrianglesFromTheFirstCorner() {
        var sut = Mesh()

        sut.addPolygon([10, 11, 12, 13, 14])

        XCTAssertEqual(sut.triangles, [10, 11, 12, 10, 12, 13, 10, 13, 14])
    }
    func testTwoCornersAreNotAPolygon() {
        var sut = Mesh()

        sut.addPolygon([10, 11])

        XCTAssertEqual(sut.triangles, [])
    }
}
