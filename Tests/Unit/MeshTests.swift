import XCTest
import simd

@testable import TalusCore

final class MeshTests: XCTestCase {
    /// A square of two triangles that do not share their vertices.
    private var twoTriangles: Mesh {
        var m = Mesh()
        m.positions = [V3(0, 0, 0), V3(1, 0, 0), V3(1, 1, 0), V3(0, 0, 0), V3(1, 1, 0), V3(0, 1, 0)]
        m.triangles = [0, 1, 2, 3, 4, 5]
        return m
    }
    private func corners(_ m: Mesh) -> [[V3]] {
        stride(from: 0, to: m.triangles.count, by: 3).map { t in
            (0..<3).map { m.positions[Int(m.triangles[t + $0])] }
        }
    }
    /// Positive when the triangles close a solid and face out.
    private func volume(_ m: Mesh) -> Float { corners(m).reduce(0) { $0 + dot($1[0], cross($1[1], $1[2])) / 6 } }
    private func box(_ m: Mesh) -> [V3] {
        [
            m.positions.reduce(V3(repeating: 9), simd_min), m.positions.reduce(V3(repeating: -9), simd_max),
        ]
    }

    func testSolidsHaveTheVolumeOfTheirFormulaAndFaceOut() {
        var ring = Object(.torus)
        ring.torusRadius = 0.4
        let expected: [(Object, Float)] = [
            (Object(.cube), 1), (Object(.sphere), .pi / 6), (Object(.cylinder), .pi / 4), (Object(.cone), .pi / 12),
            (Object(.pyramid), 1.0 / 3), (ring, 2 * .pi * .pi * 0.3 * 0.2 * 0.2),
        ]
        for (o, v) in expected {
            XCTAssertEqual(volume(Mesh.primitive(o, detail: 96)!), v, accuracy: v * 0.01, o.name)
        }
    }
    func testFlatShapesFillTheirSquare() {
        for kind in [Kind.disc, .square] {
            let b = box(Mesh.primitive(Object(kind))!)
            assertNear(b[0], V3(-0.5, 0, -0.5))
            assertNear(b[1], V3(0.5, 0, 0.5))
        }
    }
    func testAMeshTerrainUsesItsHeights() {
        var land = Object(.terrain)
        land.terrain = Terrain(n: 2, h: [1, 1, 1, 1])
        XCTAssertEqual(box(Mesh.primitive(land)!)[0].y, 0.5)
    }
    func testShapesWithoutASurfaceHaveNoMesh() {
        XCTAssertNil(Mesh.primitive(Object(.light)))
        XCTAssertNil(Mesh.primitive(Object(.plane)))
    }
    func testAStoneFillsTheUnitBoxAndDependsOnItsSeed() {
        let sut = Mesh.stone(seed: 1), b = box(sut)
        assertNear(b[0], V3(-0.5, -0.5, -0.5))
        assertNear(b[1], V3(0.5, 0.5, 0.5))
        XCTAssertNotEqual(sut, Mesh.stone(seed: 2))
    }
    func testWeldJoinsVerticesInTheSamePlace() {
        var sut = twoTriangles
        sut.weld()
        XCTAssertEqual(sut.positions.count, 4)
        XCTAssertEqual(corners(sut), corners(twoTriangles))
    }
    func testWeldKeepsTheTextureCoordinatesOfTheVerticesThatStay() {
        var sut = twoTriangles
        sut.uvs = sut.positions.map { SIMD2($0.x, $0.y) }
        sut.weld()
        XCTAssertEqual(sut.uvs, sut.positions.map { SIMD2($0.x, $0.y) })
    }
    func testWeldKeepsVerticesThatDifferOnOneAxis() {
        for axis in 0..<3 {
            var sut = Mesh()
            sut.positions = [.zero, .zero, .zero]
            sut.positions[1][axis] = 0.5
            sut.triangles = [0, 1, 2]
            sut.weld()
            XCTAssertEqual(sut.triangles, [0, 1, 0], "axis \(axis)")
        }
    }
    func testRelaxMovesACornerTowardsItsNeighbours() {
        var sut = twoTriangles
        sut.triangles = [0, 1, 2]
        sut.relax(0.5)
        // half way from (0, 0) to the middle of (1, 0) and (1, 1)
        assertNear(sut.positions[0], V3(0.5, 0.25, 0))
        assertNear(sut.positions[1], V3(0.75, 0.25, 0))
        XCTAssertEqual(sut.positions[5], V3(0, 1, 0), "a vertex without triangles stays")
    }
    func testNormalsFaceOutAndUnusedVerticesFaceUp() {
        var sut = twoTriangles
        sut.triangles = [0, 1, 2]
        sut.computeNormals()
        XCTAssertEqual([sut.normals[0], sut.normals[5]], [V3(0, 0, 1), V3(0, 1, 0)])
    }
    func testSubdivideSplitsEachTriangleInFourWithTheSameSurface() {
        var sut = twoTriangles
        sut.subdivide()
        XCTAssertEqual(sut.triangles.count, 4 * 6)
        XCTAssertEqual(sut.positions.count, 6 + 2 * 3)
        let area = corners(sut).reduce(Float(0)) { $0 + length(cross($1[1] - $1[0], $1[2] - $1[0])) / 2 }
        XCTAssertEqual(area, 1, accuracy: 1e-5)
    }
    func testSubdividePutsTextureCoordinatesHalfWay() {
        var sut = twoTriangles
        sut.uvs = sut.positions.map { SIMD2($0.x, $0.y) }
        sut.subdivide()
        XCTAssertEqual(sut.uvs, sut.positions.map { SIMD2($0.x, $0.y) })
    }
    func testAddingAMeshKeepsItsTextureCoordinates() {
        var sut = Mesh(), other = twoTriangles
        other.uvs = other.positions.map { SIMD2($0.x, $0.y) }
        sut.add(other)
        XCTAssertEqual(sut.uvs, other.uvs)
    }
    func testAMeshWithoutTextureCoordinatesGetsZeros() {
        var sut = Mesh()
        sut.add(twoTriangles)
        XCTAssertEqual(sut.uvs, [SIMD2<Float>](repeating: .zero, count: 6))
    }
    func testUnitBoxReturnsTheOldPlaceAndSize() {
        var sut = Mesh()
        sut.add(twoTriangles, Xform(pos: V3(5, 0, 0), scale: V3(4, 2, 1)).matrix)
        let old = sut.normalizeToUnitBox()
        assertNear(old.pos, V3(7, 1, 0))
        assertNear(old.scale, V3(4, 2, 0))
        assertNear(sut.positions[2], V3(0.5, 0.5, 0))
    }
    func testAddingAMeshKeepsTheTrianglesOfBoth() {
        var sut = twoTriangles
        sut.add(twoTriangles, Xform(pos: V3(9, 0, 0), scale: V3(1, 1, 1)).matrix)
        XCTAssertEqual(corners(sut).count, 4)
        XCTAssertEqual(corners(sut)[2][0], V3(9, 0, 0))
    }
}
final class BVHTests: XCTestCase {
    private let stone = Mesh.stone(seed: 4)

    func testEveryTriangleIsInOneLeaf() {
        let sut = BVH(stone), n = stone.triangles.count / 3
        XCTAssertEqual(sut.order.sorted(), (0..<Int32(n)).map { $0 })
        XCTAssertEqual(sut.nodes.reduce(0) { $0 + Int($1.count) }, n)
    }
    func testEachLeafHoldsItsTriangles() {
        let sut = BVH(stone), all = stone.triangles
        for n in sut.nodes where n.count > 0 {
            for k in sut.order[Int(n.left)..<Int(n.left + n.count)] {
                for corner in all[Int(k) * 3..<Int(k) * 3 + 3] {
                    let p = stone.positions[Int(corner)]
                    XCTAssertEqual(simd_clamp(p, n.lo, n.hi), p)
                }
            }
        }
    }
    func testBoxesInTheSamePlaceAreSplitInHalvesUntilThirtyTwo() {
        let p = [V3](repeating: V3(1, 2, 3), count: 40)
        XCTAssertEqual(BVH(lo: p, hi: p).nodes.map(\.count), [0, 20, 20])
    }
    func testEachNodeHoldsTheNodesUnderIt() {
        let sut = BVH(stone).nodes
        for n in sut where n.count == 0 {
            let both = union(
                (sut[Int(n.left)].lo, sut[Int(n.left)].hi), (sut[Int(n.left) + 1].lo, sut[Int(n.left) + 1].hi))
            XCTAssertEqual([n.lo, n.hi], [both.lo, both.hi])
        }
    }
    func testFarApartBoxesAreSplitBetweenTheGroups() {
        let x: [Float] = [0, 1, 2, 100, 101], p = x.map { V3($0, 0, 0) }
        let sut = BVH(lo: p, hi: p, leaf: 3)
        XCTAssertEqual(sut.nodes.map(\.count), [0, 3, 2])
        XCTAssertEqual(sut.nodes[1].hi.x, 2)
    }
    /// Cutting after the fourth box costs 9 × 4 + 5 × 2 = 46. Every other cut costs more.
    func testTheCutLeavesTheLeastSurfaceToTest() {
        let lo = [Float(0), 1, 2, 3, 10, 11].map { V3($0, 0, 0) }
        let sut = BVH(lo: lo, hi: lo.map { $0 + V3(1, 1, 1) })
        XCTAssertEqual(sut.nodes.map(\.count), [0, 4, 2])
    }
    /// Both GPU stacks hold 48 entries, and a walk needs one more than the depth of the tree.
    func testTheDeepestTreeFitsTheGPUStack() {
        let p = (0..<240).map { V3(Float(Foundation.pow(2.0, Double($0) - 120)), 0, 0) }
        let nodes = BVH(lo: p, hi: p, leaf: 2).nodes
        func depth(_ i: Int) -> Int {
            nodes[i].count > 0 ? 1 : 1 + max(depth(Int(nodes[i].left)), depth(Int(nodes[i].left) + 1))
        }
        XCTAssertEqual(depth(0), 42, "without a limit this tree is deeper than 60")
    }
    func testNoBoxesMakeAnEmptyTree() { XCTAssertTrue(BVH(lo: [], hi: []).nodes.isEmpty) }
}
