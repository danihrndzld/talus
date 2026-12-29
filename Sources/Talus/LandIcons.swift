import SwiftUI
import TalusCore

/// Icons that show what a tool does to land: Talus runs the tool on a small terrain and draws a cut through it.
/// The faint line is the land before.
enum LandIcon {
    private static let side = 48
    private static let hills = Terrain.make(.hills, n: side, seed: 5)
    private static let tools = Dictionary(
        uniqueKeysWithValues: TerrainTool.allCases.map { tool in
            var after = hills
            after.apply(tool, amount: 0.5, seed: 3)
            return (tool, picture(tool.rawValue, before: cut(hills), after: cut(after)))
        })
    private static let brushes = Dictionary(
        uniqueKeysWithValues: Terrain.PaintMode.allCases.map { mode in
            // the brush that restores needs land that was changed before
            let before = mode == .unpaint ? painted(hills, .raise) : hills
            return (mode, picture(mode.rawValue, before: cut(before), after: cut(painted(before, mode))))
        })

    static func image(_ t: TerrainTool) -> Image { Image(nsImage: tools[t]!) }
    static func image(_ m: Terrain.PaintMode) -> Image { Image(nsImage: brushes[m]!) }

    private static func painted(_ t: Terrain, _ mode: Terrain.PaintMode) -> Terrain {
        var t = t
        for _ in 0..<8 {
            t.paint(
                at: SIMD2(0.5, 0.5), radius: 0.4, softness: 0.8, flow: 0.8, level: 0.6, mode: mode, original: hills.h)
        }
        return t
    }
    private static func cut(_ t: Terrain) -> [Float] { (0..<side).map { t.h[side / 2 * side + $0] } }

    private static func picture(_ name: String, before: [Float], after: [Float]) -> NSImage {
        let i = NSImage(size: NSSize(width: 26, height: 20), flipped: true) { _ in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let old = line(before), new = line(after)
            let land = CGMutablePath()
            land.addLines(between: new + [CGPoint(x: 25, y: 18), CGPoint(x: 1, y: 18)])
            c.setFillColor(CGColor(gray: 0, alpha: 0.2))
            c.addPath(land)
            c.fillPath()
            for (points, alpha, width) in [(old, 0.35, 0.8), (new, 1, 1.3)] {
                c.setStrokeColor(CGColor(gray: 0, alpha: alpha))
                c.setLineWidth(width)
                c.setLineJoin(.round)
                c.addLines(between: points)
                c.strokePath()
            }
            return true
        }
        i.isTemplate = true
        i.accessibilityDescription = name
        return i
    }
    private static func line(_ h: [Float]) -> [CGPoint] {
        h.enumerated().map { CGPoint(x: 1 + 24 * CGFloat($0) / CGFloat(side - 1), y: 17.5 - 15.5 * CGFloat($1)) }
    }
}
/// The icon of a tool and its name, in a list.
struct EffectButton: View {
    let tool: TerrainTool, act: () -> Void
    var body: some View {
        Button(action: act) {
            HStack(spacing: Space.s) {
                LandIcon.image(tool); Text(tool.rawValue).font(.small).lineLimit(1);
                Spacer(minLength: 0)
            }
        }.buttonStyle(ToolStyle())
    }
}
struct BrushPicker: View {
    static let width = CGFloat(Terrain.PaintMode.allCases.count) * Size.bar
    @Binding var mode: Terrain.PaintMode
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Terrain.PaintMode.allCases) { m in
                Button {
                    mode = m
                } label: {
                    VStack(spacing: 0) {
                        LandIcon.image(m); Text(m.rawValue).font(.small).lineLimit(1)
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(ToolStyle(on: mode == m, height: Size.bar)).accessibilityAddTraits(
                    mode == m ? .isSelected : [])
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Brush")
    }
}
