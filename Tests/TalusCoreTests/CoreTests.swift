import XCTest
import simd
@testable import TalusCore

final class CoreTests: XCTestCase {
    /// Heights are stored in 16 bits, so the first save rounds them; later saves must change nothing.
    func testSavingTerrainAgainChangesNothing() throws {
        var s = Scene(), o = Object(.terrain); o.terrain = .make(.mountains, n: 128, seed: 3); s.objects = [o];
        let a = try Scene.load(s.data()), b = try Scene.load(a.data()); XCTAssertEqual(a, b);
        for (x, y) in zip(o.terrain!.h, a.objects[0].terrain!.h) {
            XCTAssertEqual(max(0, min(1, x)), y, accuracy: 1 / 131000)
        }
    }
    func near(_ a: V3, _ b: V3, _ e: Float = 1e-3, _ m: String = "", line: UInt = #line) {
        XCTAssertLessThan(length(a - b), e, "\(a) vs \(b) \(m)", line: line)
    }

    func testTransformRoundTrip() {
        var r = SplitMix(5)
        for _ in 0..<200 {
            let x = Xform(
                pos: V3(1, 2, 3),
                rot: V3(
                    .random(in: -89...89, using: &r), .random(in: -179...179, using: &r),
                    .random(in: -179...179, using: &r)), scale: V3(2, 5, 0.5));
            let m = x.matrix, n = Xform(m).matrix; for i in 0..<4 { XCTAssertLessThan(length(m[i] - n[i]), 2e-3) }
        }
    }
    func testSceneSurvivesSaving() throws {
        var s = Scene.starter(); s.merge(Presets.objects[1].items[0].make(1));
        s.merge(Presets.objects[0].items[0].make(2)); var t = Object(.terrain);
        t.terrain = .make(.hills, n: 64, seed: 3); s.objects.append(t); s.key("Camera", nil, at: 0);
        s.key("Terrain", t.id, at: 1)
        let b = try Scene.load(s.data()); XCTAssertEqual(b.objects.map(\.id), s.objects.map(\.id));
        XCTAssertEqual(b.meshes.values.first?.triangles, s.meshes.values.first?.triangles);
        XCTAssertEqual(b.objects.last!.terrain!.h[900], t.terrain!.h[900], accuracy: 2e-5);
        XCTAssertEqual(b.timeline.tracks.count, 2)
        XCTAssertThrowsError(try Scene.load(Data("{}".utf8)))
    }
    func testGroupingKeepsWorldPositions() {
        var s = Scene();
        var a = Object(.cube, "a", Xform(pos: V3(10, 0, 0), rot: V3(0, 30, 0), scale: V3(4, 4, 4))),
            b = Object(.sphere, "b", Xform(pos: V3(-10, 5, 0)))
        ; a.name = "a"; b.name = "b"; s.objects = [a, b]; let w = s.worlds()
        let g = s.group([a.id, b.id])!;
        near(s.worlds()[a.id]!.point(V3(0.5, 0.5, 0.5)), w[a.id]!.point(V3(0.5, 0.5, 0.5)));
        s[g]!.xf.pos += V3(0, 7, 0); near(s.worlds()[b.id]!.point(.zero), V3(-10, 12, 0)); s.ungroup(g);
        XCTAssertEqual(s.objects.count, 2); near(s.worlds()[b.id]!.point(.zero), V3(-10, 12, 0))
        s.reparent(a.id, to: b.id); s.reparent(b.id, to: a.id);
        XCTAssertNil(s[b.id]!.parent, "a parent cycle must be refused"); s.delete([b.id]); XCTAssertNil(s[a.id]!.parent)
    }
    func testKeyframesPathsAndTracking() {
        var s = Scene(); var o = Object(.cube, "c", Xform(pos: .zero)); s.objects = [o];
        s.key("Transform", o.id, at: 0); s[o.id]!.xf.pos = V3(10, 0, 0); s.key("Transform", o.id, at: 2);
        s.timeline.duration = 8
        near(s.at(1)[o.id]!.xf.pos, V3(5, 0, 0)); near(s.at(3)[o.id]!.xf.pos, V3(10, 0, 0)); s[o.id]!.loop = .repeat;
        near(s.at(3)[o.id]!.xf.pos, V3(5, 0, 0)); s[o.id]!.loop = .pendulum;
        near(s.at(3.5)[o.id]!.xf.pos, V3(2.5, 0, 0)); s[o.id]!.loop = .once
        s.timeline.tracks[0].curve = timeCurves[5].1; near(s.at(8)[o.id]!.xf.pos, .zero, 1e-2);
        s.timeline.tracks[0].curve = timeCurves[0].1
        let p = s.convertMotionToPath(o.id)!; near(s.at(2)[o.id]!.xf.pos, V3(10, 0, 0)); s[p]!.xf.pos.y = 4;
        near(s.at(2)[o.id]!.xf.pos, V3(10, 4, 0)); s.camera.v.pos = .zero; s.camera.target = o.id; o = s.at(2)[o.id]!;
        let f = View(s.at(2).camera).forward; near(f, normalize(V3(10, 4, 0)), 1e-2)
    }
    func testTerrainTools() {
        let t = Terrain.make(.mountains, n: 96, seed: 2);
        for k in TerrainTool.allCases {
            var u = t; u.apply(k, seed: 3); XCTAssertTrue(u.h.allSatisfy { $0 >= 0 && $0 <= 1 }, k.rawValue);
            XCTAssertNotEqual(u.h, t.h, k.rawValue)
        }; var i = t; i.apply(.invert); i.apply(.invert); XCTAssertEqual(i.h[500], t.h[500], accuracy: 1e-5);
        XCTAssertEqual(t.resized(192).sample(0.4, 0.6), t.sample(0.4, 0.6), accuracy: 0.03)
    }
    func testBVHKeepsEveryTriangle() {
        let m = Mesh.stone(seed: 4); var lo = [V3](), hi = [V3]();
        for t in stride(from: 0, to: m.triangles.count, by: 3) {
            let p = (0..<3).map { m.positions[Int(m.triangles[t + $0])] };
            lo.append(simd_min(p[0], simd_min(p[1], p[2]))); hi.append(simd_max(p[0], simd_max(p[1], p[2])))
        }; let b = BVH(lo: lo, hi: hi); XCTAssertEqual(b.order.sorted(), (0..<Int32(lo.count)).map { $0 });
        XCTAssertEqual(b.nodes.reduce(0) { $0 + Int($1.count) }, lo.count)
    }
    /// Both GPU stacks hold 48 entries, and a walk needs one more than the depth of the tree.
    func testBVHFitsTheGPUStack() {
        let x = (0..<120).map { V3(Float(Foundation.pow(2.0, Double($0) - 60)), 0, 0) }, b = BVH(lo: x, hi: x, leaf: 2);
        var todo = [(0, 1)], deepest = 0
        while let (n, d) = todo.popLast() {
            deepest = max(deepest, d);
            if b.nodes[n].count == 0 { let l = Int(b.nodes[n].left); todo += [(l, d + 1), (l + 1, d + 1)] }
        }
        XCTAssertGreaterThan(deepest, 25); XCTAssertLessThanOrEqual(deepest + 1, 48)
    }
    func testDamagedFilesAreRefusedOrRepaired() throws {
        let zeros = try (Data(count: 40 << 20) as NSData).compressed(using: .lzfse) as Data;
        XCTAssertThrowsError(try inflate(zeros, limit: 1 << 20, nil));
        XCTAssertEqual(try inflate(zeros, limit: 40 << 20, nil).count, 40 << 20)
        let shared = Budget(); shared.left = 60 << 20; _ = try inflate(zeros, shared);
        XCTAssertThrowsError(try inflate(zeros, shared), "one budget covers the whole file")
        var s = Scene(), a = Object(.group, "a"), b = Object(.group, "b"), c = Object(.group, "c"); a.parent = b.id;
        b.parent = a.id; c.parent = c.id; var twin = Object(.cube, "twin"); twin.id = a.id; twin.parent = b.id;
        s.objects = [a, b, c, twin]
        var last = Object(.group); s.objects.append(last);
        for _ in 0..<3000 { var o = Object(.group); o.parent = last.id; s.objects.append(o); last = o }
        let r = try Scene.load(s.data()), w = r.worlds(); for o in r.objects.prefix(5) { _ = r.bounds(o, w) };
        XCTAssertEqual(r.objects.count, s.objects.count);
        XCTAssertEqual(Set(r.objects.map(\.id)).count, r.objects.count); XCTAssertNil(r.objects[0].parent);
        XCTAssertEqual(r.objects[1].parent, a.id, "only the link that closes the loop is cut")
        a.parent = b.id; b.parent = a.id; s = Scene(); s.objects = [a]; var one = try Scene.load(s.data());
        s.objects = [b]; try one.merge(Scene.load(s.data())); _ = one.bounds(one.objects[0], one.worlds());
        XCTAssertNil(one.objects[0].parent)
        var m = Mesh.primitive(Object(.cube))!; m.positions[0].x = .nan; let id = UUID(); s = Scene(); s.meshes[id] = m;
        XCTAssertThrowsError(try Scene.load(s.data()))
    }
    func testMeshFormatsRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true);
        defer { try? FileManager.default.removeItem(at: dir) }
        var c = Object(.torus); c.torusRadius = 0.4; let m = Mesh.primitive(c, detail: 16)!;
        for e in Formats.meshOut {
            let u = dir.appendingPathComponent("t.\(e)"); try Formats.writeMesh(m, u);
            let r = try Formats.readMesh(e == "usda" ? u : u); XCTAssertEqual(r.triangles.count, m.triangles.count, e);
            let hi = r.positions.reduce(V3(repeating: -9), simd_max);
            near(hi, m.positions.reduce(V3(repeating: -9), simd_max), 1e-3, e)
        }
        let t = Terrain.make(.hills, n: 64, seed: 1);
        for e in Formats.heightOut {
            let u = dir.appendingPathComponent("h.\(e)"); try Formats.writeHeights(t, u);
            let r = try Formats.readHeights(u, size: 64); XCTAssertEqual(r.h[2000], t.h[2000], accuracy: 0.01, e)
        }
        try Data("junk".utf8).write(to: dir.appendingPathComponent("x.3ds"));
        XCTAssertThrowsError(try Formats.readMesh(dir.appendingPathComponent("x.3ds")));
        XCTAssertThrowsError(try LegacyImport(Data("CCmF".utf8)))
    }
    func testAdaptiveTerrainMeshUsesFewerTriangles() {
        let t = Terrain.make(.mesas, n: 129, seed: 5);
        XCTAssertLessThan(t.mesh(grid: 129, error: 0.02).triangles.count, t.mesh(grid: 129).triangles.count)
    }
}
final class RenderTests: XCTestCase {
    /// Object ID and depth at the centre of a small picture looking down +Z from z = -50.
    func probe(_ objs: [Object], group: Bool = false, meshes: [UUID: Mesh] = [:], x: Int = 32) throws -> SIMD4<Float> {
        var s = Scene(); s.objects = objs; s.meshes = meshes; if group { s.group(Set(objs.map(\.id))) };
        s.camera.v.pos = V3(0, 0, -50); s.camera.v.pitch = 0;
        let j = try Renderer.shared.get().job(s, width: 65, height: 65, mode: .objectID); try j.step();
        return j.pixel(x, 32)
    }
    func testDepthOfEveryShape() throws {
        let id = UUID();
        let z: [(Kind, Float)] = [
            (.sphere, 40), (.cylinder, 40), (.cube, 40), (.pyramid, 45), (.cone, 45), (.mesh, 40), (.terrain, 40),
            (.torus, 40),
        ]
        for (k, d) in z {
            var o = Object(k); o.torusRadius = 0.25; if k == .mesh { o.mesh = id };
            if k == .terrain { o.terrain = Terrain(n: 64, h: [Float](repeating: 0.9, count: 4096)) };
            let p = try probe([o], meshes: [id: Mesh.primitive(Object(.cube))!]); XCTAssertEqual(p.x, 1, "\(k)");
            XCTAssertEqual(p.y, d, accuracy: 0.05, "\(k)")
        }
    }
    func testBooleans() throws {
        func ball(_ b: BooleanOp, _ z: Float, _ s: Float) -> Object {
            var o = Object(.sphere, "s", Xform(pos: V3(0, 0, z), scale: V3(s, s, s))); o.boolean = b; return o
        }
        XCTAssertEqual(
            try probe([ball(.positive, 0, 20), ball(.negative, -10, 10)], group: true).y, 45, accuracy: 0.05)  // dent
        XCTAssertEqual(try probe([ball(.positive, 0, 20), ball(.intersect, 8, 20)], group: true).y, 48, accuracy: 0.05)  // lens
        XCTAssertEqual(try probe([ball(.positive, 0, 20), ball(.intersect, 60, 20)], group: true).y, -1)  // nothing in common
        XCTAssertEqual(try probe([ball(.negative, 0, 20)], group: true).y, -1);
        XCTAssertEqual(try probe([ball(.neutral, 0, 20)], group: true).y, 40, accuracy: 0.05)
    }
    func testCameraInsideNegativeSolid() throws {
        var a = Object(.cube, "a", Xform(pos: .zero, scale: V3(120, 120, 120))),
            b = Object(.sphere, "b", Xform(pos: V3(0, 0, -50), scale: V3(30, 30, 30)))
        ; a.boolean = .positive; b.boolean = .negative;
        XCTAssertEqual(try probe([a, b], group: true).y, 15, accuracy: 0.05)
    }
    /// macOS stops GPU work that holds up the screen, so even heavy scenes must be sent in short pieces.
    func testHeavyScenesUseShortSubmissions() throws {
        let r = try Renderer.shared.get(); var s = Scene.starter(); s.camera.v.pos = V3(0, 12, -50);
        s.camera.v.pitch = 0; s.sky = Presets.skies.first { $0.name == "Ember Dusk" }!
        var ground = Object(.plane, "ground"),
            ball = Object(.sphere, "ball", Xform(pos: V3(0, 14, 0), scale: V3(24, 24, 24)))
        ; let all = Presets.materials.flatMap(\.items); ball.material = all.first { $0.name == "Clear Glass" }!
        for n in ["Mud Flat", "Open Sea", "Ground Mist", "Cumulus Puff"] {
            let m = all.first { $0.name == n }!; ground.material = m; s.objects = [ground, ball];
            let j = try r.job(s, width: 640, height: 360, options: RenderOptions(s.render)); try j.step(); try j.step();
            print("longest \(n) \(j.longest) s, two passes \(j.seconds) s"); XCTAssertLessThan(j.longest, 0.04, n)
        }
    }
    func testInterruptedWorkIsSentAgain() throws {
        let r = try Renderer.shared.get(), s = Scene.starter(), a = try r.job(s, width: 200, height: 120),
            b = try r.job(s, width: 200, height: 120)
        ; var n = 0
        b.interrupt = {
            n += 1; return n < 40 && n % 3 == 0
        }; for _ in 0..<3 { try a.step(); try b.step() }; XCTAssertGreaterThan(n, 10); XCTAssertEqual(b.sample, 3)
        for y in 0..<120 {
            for x in 0..<200 {
                let p = a.pixel(x, y), q = b.pixel(x, y); XCTAssertGreaterThanOrEqual(q.w, 3);
                XCTAssertLessThan(simd_reduce_max(abs(p / p.w - q / q.w)), 0.35, "\(x) \(y)")
            }
        }
        b.interrupt = { true }; XCTAssertThrowsError(try b.step()); b.interrupt = { false }; try b.step();
        XCTAssertEqual(b.sample, 4)  // Resume works after giving up
    }
    func testEveryPresetRenders() throws {
        let r = try Renderer.shared.get(); var s = Scene.starter();
        var o = Object(.sphere, "ball", Xform(pos: V3(0, 10, -60))); s.objects.append(o)
        func mean(_ s: Scene) throws -> Float {
            let j = try r.job(s, width: 48, height: 32); try j.step(); var t: Float = 0;
            for y in 0..<32 {
                for x in 0..<48 { let p = j.pixel(x, y); XCTAssertTrue(p.x.isFinite && p.x >= 0); t += p.x + p.y + p.z }
            }; return t / 4608
        }
        for g in Presets.materials {
            for m in g.items { o.material = m; s.objects[1] = o; XCTAssertGreaterThan(try mean(s), 0.02, m.name) }
        }; for k in Presets.skies { s.sky = k; XCTAssertGreaterThan(try mean(s), 0.003, k.name) }
    }
}
/// Runs only when TALUS_LEGACY points at a folder with the user's own Bryce files.
final class LegacyTests: XCTestCase {
    func testOwnFiles() throws {
        guard let root = ProcessInfo.processInfo.environment["TALUS_LEGACY"] else {
            throw XCTSkip("set TALUS_LEGACY to test Bryce files")
        }
        let e = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil)!,
            files = e.compactMap { $0 as? URL }.filter {
                ["br4", "obp", "mat"].contains($0.pathExtension.lowercased())
            }
        ; var objs = 0, bad: [String] = []; let n = files.count, lock = NSLock(); var named = 0, agree = 0
        DispatchQueue.concurrentPerform(iterations: n) { k in
            let u = files[k];
            do {
                let i = try LegacyImport(Data(contentsOf: u)); _ = try Scene.load(i.scene.data());
                if u.pathExtension.lowercased() != "mat" && i.scene.objects.isEmpty { throw LegacyImport.Failure.empty };
                let
                    std = i.scene.objects.filter { o in
                        [Kind.sphere, .cylinder, .cone, .pyramid, .torus].contains {
                            o.name.hasPrefix($0.rawValue.capitalized + " ")
                        } && o.kind != .light
                    }, ok = std.filter { $0.name.hasPrefix($0.kind.rawValue.capitalized) }.count
                ;
                lock.withLock {
                    objs += i.scene.objects.count; named += std.count; agree += ok
                }
            } catch { lock.withLock { bad.append("\(u.lastPathComponent): \(error.localizedDescription)") } }
        }
        print("legacy files", n, "objects", objs, "failures", bad);
        print("names that match shapes", agree, "of", named); XCTAssertTrue(bad.isEmpty, "\(bad)");
        XCTAssertGreaterThan(Double(agree), Double(named) * 0.95)
    }
}
