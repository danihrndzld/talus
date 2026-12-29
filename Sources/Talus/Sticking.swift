import AppKit
import TalusCore

/// The small tap of the trackpad when something falls into place.
enum Haptics {
    private static var last = Date.distantPast
    static func tap() {
        // taps closer than this blur into a buzz
        guard !Prefs.checking, Date().timeIntervalSince(last) > 0.08 else { return }
        last = Date()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
    }
}
/// A drag along a line of time that holds at some of its times. Option goes past them.
struct TimeMagnet {
    private var magnet = Magnet(grab: 5, keep: 10)
    /// The time at `x` on a line `width` wide and `length` seconds long.
    mutating func time(at x: CGFloat, _ width: CGFloat, _ length: Double, _ times: [Double], on: Bool) -> Double {
        let scale = Double(width) / max(0.01, length)
        let places = times.map { Magnet.Contact("\($0)", Float($0 * scale)) }
        let free = !on || NSEvent.modifierFlags.contains(.option)
        if magnet.move(Float(x), places, point: 1, free: free).caught { Haptics.tap() }
        return times.first { "\($0)" == magnet.held } ?? Double(x) / scale
    }
    var holds: Bool { magnet.held != nil }
}
