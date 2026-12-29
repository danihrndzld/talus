import CoreGraphics
import Foundation
import UniformTypeIdentifiers

extension Formats {
    public static func readHeights(_ url: URL, size: Int? = nil) throws -> Terrain {
        let data = try Data(contentsOf: url), ext = url.pathExtension.lowercased()
        let terrain: Terrain
        switch ext {
        case "pgm": terrain = try PGMReader.read([UInt8](data))
        case "dem": terrain = try DEMReader.read(data)
        default:
            guard let image = decodeImage(data) else { throw FormatError.unsupported(ext) }
            terrain = heights(from: image, size: size ?? 512)
        }
        return size.map { terrain.resized($0) } ?? terrain
    }
    public static func heights(from i: CGImage, size n: Int) -> Terrain {
        var pixels = [UInt16](repeating: 0, count: n * n)
        pixels.withUnsafeMutableBytes {
            let c = CGContext(
                data: $0.baseAddress, width: n, height: n, bitsPerComponent: 16, bytesPerRow: n * 2,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: gray16.rawValue)
            c?.interpolationQuality = .high
            c?.draw(i, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        return Terrain(n: n, h: pixels.map { Float($0) / 65535 })
    }
    public static func writeHeights(_ t: Terrain, _ url: URL) throws {
        let steps = t.h.map { UInt16((max(0, min(1, $0)) * 65535).rounded()) }, data: Data
        switch url.pathExtension.lowercased() {
        case "pgm": data = Data("P5\n\(t.n) \(t.n)\n65535\n".utf8) + bytes(steps.map(\.bigEndian))
        case "png": data = try png(bytes(steps.map(\.littleEndian)), size: t.n)
        case let e: throw FormatError.unsupported(e)
        }
        try data.write(to: url, options: .atomic)
    }

    private static let gray16 = CGBitmapInfo(
        rawValue: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)
    private static func bytes(_ v: [UInt16]) -> Data { v.withUnsafeBytes { Data($0) } }
    private static func png(_ pixels: Data, size n: Int) throws -> Data {
        guard let source = CGDataProvider(data: pixels as CFData),
            let image = CGImage(
                width: n, height: n, bitsPerComponent: 16, bitsPerPixel: 16, bytesPerRow: n * 2,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: gray16, provider: source, decode: nil,
                shouldInterpolate: false, intent: .defaultIntent),
            let png = encode(image, as: .png)
        else { throw FormatError.damaged("the image could not be encoded") }
        return png
    }
}

/// A rectangular grid of heights, as most files store them.
private struct HeightGrid {
    let width: Int, height: Int, values: [Float]

    /// Terrains are square, so the shorter side is stretched.
    func terrain() -> Terrain {
        let n = max(16, min(4096, max(width, height)))
        var t = Terrain.flat(n)
        t.fill { i, j in
            sample(Float(i) / Float(n - 1) * Float(width - 1), Float(j) / Float(n - 1) * Float(height - 1))
        }
        return t
    }
    private func sample(_ x: Float, _ y: Float) -> Float {
        let left = Int(x), top = Int(y), right = min(left + 1, width - 1), bottom = min(top + 1, height - 1)
        let u = x - Float(left), v = y - Float(top)
        func row(_ j: Int) -> Float { values[j * width + left] * (1 - u) + values[j * width + right] * u }
        return row(top) * (1 - v) + row(bottom) * v
    }
}

/// Portable graymaps: P2 lists the heights as text and P5 as bytes.
private struct PGMReader {
    private static let newline = UInt8(ascii: "\n"), comment = UInt8(ascii: "#"), space = UInt8(ascii: " ")
    private let data: [UInt8]
    private var at = 0

    static func read(_ data: [UInt8]) throws -> Terrain {
        var r = PGMReader(data: data)
        let kind = r.word()
        guard ["P2", "P5"].contains(kind), let w = r.number(in: 2...16384), let h = r.number(in: 2...16384),
            let top = r.number(in: 1...65535)
        else { throw FormatError.damaged("bad PGM header") }
        let raw = try kind == "P2" ? r.textValues(w * h) : r.byteValues(w * h, wide: top > 255)
        return HeightGrid(width: w, height: h, values: raw.map { Float($0) / Float(top) }).terrain()
    }
    private init(data: [UInt8]) { self.data = data }

    private mutating func skip(while test: (UInt8) -> Bool) { while at < data.count, test(data[at]) { at += 1 } }
    private mutating func word() -> String {
        skip { $0 <= Self.space }
        while at < data.count, data[at] == Self.comment {
            skip { $0 != Self.newline }
            skip { $0 <= Self.space }
        }
        let start = at
        skip { $0 > Self.space }
        return String(decoding: data[start..<at], as: UTF8.self)
    }
    private mutating func number(in range: ClosedRange<Int>) -> Int? {
        Int(word()).flatMap { range.contains($0) ? $0 : nil }
    }
    private mutating func textValues(_ count: Int) throws -> [Int] {
        try (0..<count).map { _ in
            guard let v = Int(word()) else { throw FormatError.damaged("too few heights") }
            return v
        }
    }
    private func byteValues(_ count: Int, wide: Bool) throws -> [Int] {
        let start = at + 1, size = wide ? 2 : 1
        guard data.count - start >= count * size else { throw FormatError.damaged("too few heights") }
        return (0..<count).map {
            let i = start + $0 * size
            return wide ? Int(data[i]) << 8 | Int(data[i + 1]) : Int(data[i])
        }
    }
}

/// USGS ASCII DEM: one 1024-byte header block, then one profile per column, from south to north.
private struct DEMReader {
    private static let block = 1024, profileHeader = 144, digits = 6, noData: Float = -30000
    private let text: [UInt8]

    static func read(_ data: Data) throws -> Terrain {
        let reader = DEMReader(text: data.filter { $0 != 10 && $0 != 13 })
        guard reader.text.count > 2 * block else { throw FormatError.damaged("too short for a DEM") }
        let columns = try reader.profiles()
        guard columns.count > 1, let height = columns.map(\.count).max() else {
            throw FormatError.damaged("no elevation profiles")
        }
        return grid(columns, height: height).terrain()
    }
    private func number(_ at: Int, _ length: Int) -> Double? {
        guard at + length <= text.count else { return nil }
        let s = String(decoding: text[at..<at + length], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return Double(s.replacingOccurrences(of: "D", with: "E"))
    }
    private func profiles() throws -> [[Float]] {
        var at = Self.block, columns: [[Float]] = []
        while at + Self.profileHeader <= text.count,
            let rows = number(at + 12, Self.digits).flatMap({ Int(exactly: $0) }), (1..<20000).contains(rows)
        { columns.append(try profile(&at, rows: rows)) }
        return columns
    }
    /// A profile fills as many blocks as it needs. The first has room for 146 heights and the others for 170.
    private func profile(_ at: inout Int, rows: Int) throws -> [Float] {
        var column: [Float] = [], start = at + Self.profileHeader, room = 146
        while column.count < rows {
            for i in 0..<min(room, rows - column.count) {
                let place = start + i * Self.digits
                guard let v = number(place, Self.digits), v.isFinite else {
                    throw FormatError.damaged("bad elevation at byte \(place)")
                }
                column.append(Float(v))
            }
            at += Self.block
            start = at
            room = 170
        }
        return column
    }
    /// Heights from 0 to 1 with north at the top.
    private static func grid(_ columns: [[Float]], height: Int) -> HeightGrid {
        let known = columns.joined().filter { $0 > noData }, lowest = known.min() ?? 0
        let range = max((known.max() ?? 1) - lowest, 1e-6), width = columns.count
        var values = [Float](repeating: 0, count: width * height)
        for (x, column) in columns.enumerated() {
            for (y, v) in column.enumerated() { values[(height - 1 - y) * width + x] = max(0, v - lowest) / range }
        }
        return HeightGrid(width: width, height: height, values: values)
    }
}
