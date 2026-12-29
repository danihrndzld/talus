import Foundation
import simd

/// The record of one object: its transform, and the data of its shape.
struct LegacyShape {
    enum Body {
        case light(Light), mesh(Mesh), terrain(Terrain), path([V3]), pathWithoutCurve
        case primitive(LegacyKind), unreadable
    }
    let name: String, world: float4x4, boolean: BooleanOp, body: Body

    /// Returns nil when the record is something other than an object.
    init?(_ r: LegacyRecord, name: String) {
        let form = r.int(0x114), isInLibrary = form == 2
        // Libraries keep 648 more bytes before the shape data.
        let data = Data(record: r, shift: isInLibrary ? 648 : 0)
        let isObject = r.int(0x118) & 0x0800_0000 != 0 || form == 1 && !name.isEmpty
        guard data.size >= 640, form == 1 || form == 2, isObject else { return nil }
        guard length(r.doubles3(0x188)) > 1e-9 || length(r.doubles3(0x1a0)) > 1e-9 else { return nil }
        let flags = r.int(0x11c)
        self.name = name
        world = r.matrix(0x188)
        boolean = Self.boolean(flags)
        body = data.body(name: name.lowercased(), flags: flags, local: r.matrix(0x128))
    }
    private static func boolean(_ flags: Int) -> BooleanOp {
        if flags & 0x08 != 0 { return .positive }
        if flags & 0x10 != 0 { return .negative }
        return flags & 0x20 != 0 ? .intersect : .neutral
    }

    /// The part of the record whose place depends on `shift`.
    private struct Data {
        let record: LegacyRecord, shift: Int
        var size: Int { record.size - shift }

        /// The class of a shape is not stored, so its size, counts and name have to tell.
        func body(name: String, flags: Int, local: float4x4) -> Body {
            if isLight(name) { return .light(light(isSpot: flags & 4 != 0)) }
            if let counts = MeshCounts(self) { return mesh(counts, local).map { .mesh($0) } ?? .unreadable }
            if let n = terrainSize { return terrain(n).map { .terrain($0) } ?? .unreadable }
            if name.hasPrefix("path") { return path }
            return size > 2000 ? .unreadable : .primitive(LegacyKind(name: name))
        }

        private func isLight(_ name: String) -> Bool {
            (820...870).contains(size) && ["light", "radial", "parallel"].contains { name.contains($0) }
        }
        private func light(isSpot: Bool) -> Light {
            var l = Light(isSpot ? .spot : .radial)
            l.v.color = simd_clamp(record.floats3(shift + 0x290), .zero, V3(repeating: 2))
            l.v.intensity = max(0.1, min(4, record.double(shift + 0x29c) / 8))
            l.v.range = 6 * LegacyImport.unit
            return l
        }

        /// How much a mesh record holds. The counts must add up to the size of the record.
        private struct MeshCounts {
            static let start = 860, point = 24, uv = 8, face = 76
            let points: Int, normals: Int, faces: Int, uvs: Int

            init?(_ d: Data) {
                points = d.record.int(d.shift + 0x290)
                normals = d.record.int(d.shift + 0x294)
                faces = d.record.int(d.shift + 0x298)
                uvs = d.record.int(d.shift + 0x29c)
                guard points > 2, faces > 0, d.size > 900, d.size == facesStart + Self.face * faces else { return nil }
            }
            var facesStart: Int { Self.start + Self.point * (points + normals) + Self.uv * uvs }
        }
        private func mesh(_ c: MeshCounts, _ local: float4x4) -> Mesh? {
            let start = shift + LegacyRecord.header
            var m = Mesh()
            m.positions = (0..<c.points).map {
                local.point(record.doubles3(start + MeshCounts.start + $0 * MeshCounts.point))
            }
            for t in 0..<c.faces {
                let corners = (0..<3).map { record.int(start + c.facesStart + t * MeshCounts.face + $0 * 4) }
                if corners.allSatisfy({ $0 < c.points }) { m.triangles += [0, 2, 1].map { UInt32(corners[$0]) } }
            }
            return m.triangles.isEmpty ? nil : m
        }

        private static let heightsStart = 0x390
        private var terrainSize: Int? {
            let n = record.int(shift + 0x2ec), isPowerOfTwo = n & (n - 1) == 0
            return size > 900 && (16...4096).contains(n) && isPowerOfTwo ? n : nil
        }
        private func terrain(_ n: Int) -> Terrain? {
            let count = n * n, isPacked = record.tag(shift + 0x2f4) == "rle_"
            let raw = isPacked ? unpackHeights(count) : plainHeights(count)
            guard raw.count == count else { return nil }
            // Windows files mix both byte orders for heights. The right one gives the smoother land.
            let swapped = raw.map(\.byteSwapped)
            func roughness(_ v: [UInt16]) -> Int {
                zip(v, v.dropFirst()).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            }
            let heights = roughness(swapped) < roughness(raw) ? swapped : raw
            return Terrain(n: n, h: heights.map { Float($0) / 65535 })
        }
        private func plainHeights(_ count: Int) -> [UInt16] {
            guard size - 900 >= count * 2 else { return [] }
            return (0..<count).map { UInt16(record.big16(shift + Self.heightsStart + $0 * 2)) }
        }
        /// Pairs of a run length and the height that repeats.
        private func unpackHeights(_ count: Int) -> [UInt16] {
            let start = shift + Self.heightsStart
            let end = min(LegacyRecord.header + record.size, start + record.int(shift + 0x2f8))
            var out: [UInt16] = [], at = start
            out.reserveCapacity(count)
            while at + 4 <= end, out.count < count {
                let height = UInt16(record.big16(at + 2))
                out += repeatElement(height, count: min(record.big16(at), count - out.count))
                at += 4
            }
            return out
        }

        private var path: Body {
            let count = record.int(shift + 0x294)
            guard count > 1, size == 704 + 100 * count else { return .pathWithoutCurve }
            return .path((0..<count).map { record.doubles3(shift + 0x2cc + $0 * 100) })
        }
    }
}
