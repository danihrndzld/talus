import simd

/// The shader reads rows of four floats. Whole numbers travel in them as raw bits.
typealias F4 = SIMD4<Float>
/// A damaged file can hold any number; the shader has a default for the ones it does not know.
func bits(_ v: Int) -> Float { Float(bitPattern: UInt32(clamping: v)) }
func bits(_ v: UInt32) -> Float { Float(bitPattern: v) }
func bits(_ v: Int32) -> Float { Float(bitPattern: UInt32(bitPattern: v)) }
/// One bit per switch, starting with the lowest.
func flags(_ on: Bool...) -> UInt32 { on.reversed().reduce(0) { $0 << 1 | ($1 ? 1 : 0) } }
func u4(_ a: UInt32, _ b: UInt32 = 0, _ c: UInt32 = 0, _ d: UInt32 = 0) -> F4 { F4(bits(a), bits(b), bits(c), bits(d)) }
func rows(_ m: float4x4) -> [F4] {
    let t = m.transpose
    return [t[0], t[1], t[2]]
}
/// Inverse that also works for objects squeezed flat.
func affineInverse(_ m: float4x4) -> float4x4 {
    var m = m
    for i in 0..<3 where length(m[i]) < 1e-6 { m[i][i] += 1e-6 }
    return m.inverse
}
