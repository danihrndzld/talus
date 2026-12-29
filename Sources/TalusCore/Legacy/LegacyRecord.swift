import Foundation
import simd

/// One record of a Bryce 4 file: `size + 12`, `size`, a flag, then the payload.
/// Offsets count from the start of the record. Payloads use the byte order of the computer that saved them.
struct LegacyRecord {
    static let header = 12
    private static let firstRecord = 0x290

    private let bytes: Bytes
    let start: Int, size: Int
    let isBig: Bool

    /// Finds every record. The two sizes at the start of each one are always big-endian.
    static func all(in bytes: Bytes) -> [LegacyRecord] {
        var found: [LegacyRecord] = [], at = firstRecord
        while at + 16 < bytes.count {
            let whole = bytes.big32(at), size = bytes.big32(at + 4)
            if whole == size + header, size > 8, at + whole <= bytes.count {
                found.append(LegacyRecord(bytes: bytes, start: at, size: size, isBig: true))
                at += whole
            } else {
                at += 1
            }
        }
        return found
    }
    /// The same record in the first byte order that passes the test.
    func ordered(where test: (LegacyRecord) -> Bool) -> LegacyRecord? {
        [true, false].lazy.map { LegacyRecord(bytes: bytes, start: start, size: size, isBig: $0) }.first(where: test)
    }

    func int(_ o: Int) -> Int { isBig ? bytes.big32(start + o) : bytes.little32(start + o) }
    func float(_ o: Int) -> Float {
        let v = isBig ? bytes.bigFloat(start + o) : bytes.littleFloat(start + o)
        return v.isFinite ? v : 0
    }
    func double(_ o: Int) -> Float {
        let a = UInt64(int(o)), b = UInt64(int(o + 4)), v = Double(bitPattern: isBig ? a << 32 | b : b << 32 | a)
        return v.isFinite && abs(v) < 1e12 ? Float(v) : 0
    }
    func floats3(_ o: Int) -> V3 { V3(float(o), float(o + 4), float(o + 8)) }
    func doubles3(_ o: Int) -> V3 { V3(double(o), double(o + 8), double(o + 16)) }
    /// Basis vectors, then the origin.
    func matrix(_ o: Int) -> float4x4 {
        float4x4(
            SIMD4(doubles3(o), 0), SIMD4(doubles3(o + 24), 0), SIMD4(doubles3(o + 48), 0), SIMD4(doubles3(o + 72), 1))
    }
    func tag(_ o: Int) -> String {
        let t = bytes.tag(start + o)
        return isBig ? t : String(t.reversed())
    }
    func name(_ o: Int, _ length: Int = 32) -> String {
        let from = min(start + o, bytes.count),
            text = bytes.data[from..<min(bytes.count, from + length)].prefix { $0 != 0 }
        return (String(bytes: text, encoding: .macOSRoman) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
    }
    /// Heights and run lengths are big-endian in every file.
    func big16(_ o: Int) -> Int { bytes.big16(start + o) }
}
