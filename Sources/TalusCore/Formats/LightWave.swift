import simd

/// Reads the points and polygons of LightWave 5 (LWOB) and LightWave 6 (LWO2) objects.
struct LightWaveReader {
    private let bytes: Bytes
    private let isVersion6: Bool
    private var mesh = Mesh()
    private var firstPoint = 0

    static func read(_ bytes: Bytes) throws -> Mesh {
        guard bytes.tag(0) == "FORM", ["LWOB", "LWO2"].contains(bytes.tag(8)) else {
            throw FormatError.damaged("missing LightWave signature")
        }
        var reader = LightWaveReader(bytes: bytes, isVersion6: bytes.tag(8) == "LWO2")
        reader.readChunks()
        return reader.mesh
    }
    private init(bytes: Bytes, isVersion6: Bool) { self.bytes = bytes; self.isVersion6 = isVersion6 }

    private mutating func readChunks() {
        var at = 12
        while at + 8 <= bytes.count {
            let length = bytes.big32(at + 4), body = at + 8..<min(bytes.count, at + 8 + length)
            switch bytes.tag(at) {
            case "PNTS": addPoints(body)
            case "POLS": addPolygons(body)
            default: break
            }
            at += 8 + length + length % 2
        }
    }
    private mutating func addPoints(_ body: Range<Int>) {
        firstPoint = mesh.positions.count
        for i in 0..<body.count / 12 {
            let at = body.lowerBound + i * 12
            mesh.positions.append(V3(bytes.bigFloat(at), bytes.bigFloat(at + 4), bytes.bigFloat(at + 8)))
        }
    }
    private mutating func addPolygons(_ body: Range<Int>) {
        var at = body.lowerBound
        if isVersion6 {
            guard bytes.tag(at) == "FACE" else { return }
            at += 4
        }
        while at + 2 <= body.upperBound {
            // Version 6 keeps flags in the top six bits of the count.
            let count = bytes.big16(at) & (isVersion6 ? 0x3FF : 0xFFFF)
            at += 2
            var corners: [UInt32] = []
            while corners.count < count, at < body.upperBound { corners.append(readIndex(&at)) }
            if !isVersion6 { skipSurface(&at) }
            mesh.addPolygon(corners)
        }
    }
    /// Version 6 writes large indices in four bytes, marked by a first byte of 0xFF.
    private func readIndex(_ at: inout Int) -> UInt32 {
        let isLong = isVersion6 && bytes.data[at] == 0xFF
        let index = isLong ? bytes.big32(at) & 0xFFFFFF : bytes.big16(at)
        at += isLong ? 4 : 2
        return UInt32(firstPoint + index)
    }
    /// Version 5 ends a polygon with its surface. A negative surface is followed by a count of detail polygons.
    private func skipSurface(_ at: inout Int) { at += bytes.big16(at) > 0x7FFF ? 4 : 2 }
}
