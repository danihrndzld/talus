import SwiftUI
import TalusCore

/// Talus draws its own small pictures of shapes, lights and land. They share one light from the upper left, one line and three depths of shade.
/// They are template images, so they take the colour of the text around them, also inside menus.
enum Glyph: String, CaseIterable {
    case sphere, torus, cylinder, cube, pyramid, cone, disc, square, stone, terrain, water, slab, mesh, group, path
    case radialLight, spotLight, squareSpotLight, parallelLight, roundParallelLight, magnet

    var image: Image { Image(nsImage: Self.pictures[self]!) }
    private static let pictures = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.picture()) })

    private func picture() -> NSImage {
        let i = NSImage(size: NSSize(width: 20, height: 20), flipped: true) { _ in
            NSGraphicsContext.current.map { draw(Pen(c: $0.cgContext)) } != nil
        }
        i.isTemplate = true
        i.accessibilityDescription = rawValue
        return i
    }
    private func draw(_ p: Pen) {
        switch self {
        case .sphere, .torus, .cylinder, .cone, .disc: drawRound(p)
        case .cube, .pyramid, .square, .stone, .slab, .mesh: drawFaceted(p)
        case .terrain, .water, .group, .path, .magnet: drawOther(p)
        default: drawLight(p)
        }
    }
    private func drawRound(_ p: Pen) {
        switch self {
        case .sphere:
            let ball = p.oval(10, 10, 7.25, 7.25)
            p.fill(ball, .light)
            p.fill(ball, .dark, without: p.oval(7.6, 7.4, 7.6, 7.6))
            p.stroke(ball)
        case .torus:
            let ring = p.oval(10, 10.25, 8, 5.5), hole = p.oval(10, 9.5, 3.1, 1.6)
            p.fill(ring, .light, without: hole)
            p.fill(ring, .dark, without: p.oval(9, 8.6, 8.2, 5.4))
            p.stroke(ring)
            p.stroke(hole)
        case .cylinder:
            p.fill(p.barrel(left: 4.25, right: 15.75), .middle)
            p.fill(p.barrel(left: 10.5, right: 15.75), .dark)
            p.stroke(p.barrel(left: 4.25, right: 15.75))
            p.stroke(p.oval(10, 5, 5.75, 2.25))
        case .cone:
            let body = p.cone(apex: CGPoint(x: 10, y: 2.5), base: CGRect(x: 3.25, y: 12.25, width: 13.5, height: 5))
            p.fill(body, .light)
            p.fill(body, .dark, inside: CGRect(x: 11, y: 0, width: 9, height: 20))
            p.stroke(body)
        default:
            p.fill(p.oval(10, 10.5, 8, 3.75), .middle)
            p.stroke(p.oval(10, 10.5, 8, 3.75))
        }
    }
    private func drawFaceted(_ p: Pen) {
        switch self {
        case .cube: p.box(top: 2.5, half: 7, depth: 3.75, height: 7.5)
        case .slab: p.box(top: 5, half: 8.25, depth: 4, height: 3)
        case .pyramid:
            p.face([(10, 2.5), (8.5, 17.25), (2.25, 13.25)], .light)
            p.face([(10, 2.5), (8.5, 17.25), (17.75, 13.25)], .dark)
        case .square: p.face([(10, 5.75), (18, 10.25), (10, 14.75), (2, 10.25)], .middle)
        case .stone:
            p.face([(5, 7), (10.5, 3), (9, 9.5), (2.75, 13.25)], .light)
            p.face([(10.5, 3), (15.75, 6.25), (17.25, 12.5), (9, 9.5)], .middle)
            p.face([(2.75, 13.25), (9, 9.5), (12.75, 17), (6, 17)], .middle)
            p.face([(9, 9.5), (17.25, 12.5), (12.75, 17)], .dark)
        default:
            p.face([(10, 2.25), (10, 17.75), (3, 10)], .light)
            p.face([(10, 2.25), (17, 10), (12.25, 11.25)], .middle)
            p.face([(12.25, 11.25), (17, 10), (10, 17.75)], .dark)
            p.line([(3, 10), (12.25, 11.25), (10, 2.25)])
            p.line([(12.25, 11.25), (10, 17.75)])
        }
    }
    private func drawOther(_ p: Pen) {
        switch self {
        case .terrain:
            p.face([(1.75, 16), (7.5, 5), (11.25, 11.5), (13.5, 8.5), (18.25, 16)], .light)
            p.shade([(7.5, 5), (11.25, 11.5), (8.75, 16), (12.5, 16), (9.5, 11)], .dark)
            p.shade([(13.5, 8.5), (18.25, 16), (13.75, 16)], .dark)
        case .magnet:
            // a horseshoe with darker ends
            let shoe = p.oval(10, 11, 7.25, 7.25).union(p.bar(2.75, 3, 14.5, 8))
                .subtracting(p.oval(10, 11, 2.75, 2.75).union(p.bar(7.25, 0, 5.5, 11)))
            p.fill(shoe, .light)
            p.fill(shoe, .dark, inside: CGRect(x: 0, y: 0, width: 20, height: 7))
            p.stroke(shoe)
            p.line([(2.75, 7), (7.25, 7)])
            p.line([(12.75, 7), (17.25, 7)])
        case .water:
            for y in [CGFloat(5.5), 10, 14.5] { p.wave(y) }
        case .group:
            p.stroke(
                CGPath(
                    roundedRect: CGRect(x: 2, y: 2, width: 16, height: 16), cornerWidth: 4, cornerHeight: 4,
                    transform: nil), dash: [2.6, 2.2])
            p.fill(p.oval(7.6, 7.6, 2.6, 2.6), .dark)
            p.stroke(p.oval(7.6, 7.6, 2.6, 2.6))
            p.face([(10.5, 10.5), (15, 10.5), (15, 15), (10.5, 15)], .light)
        default:
            p.curve(from: (4, 15.5), (4, 6), (16, 14), to: (16, 4.5))
            for c in [(CGFloat(4), CGFloat(15.5)), (16, 4.5)] { p.dot(c.0, c.1, 2.1) }
        }
    }
    private func drawLight(_ p: Pen) {
        switch self {
        case .radialLight:
            p.fill(p.oval(10, 10, 3.5, 3.5), .dark)
            p.stroke(p.oval(10, 10, 3.5, 3.5))
            for k in 0..<8 {
                let a = CGFloat(k) * .pi / 4
                p.line([(10 + cos(a) * 5.9, 10 + sin(a) * 5.9), (10 + cos(a) * 8, 10 + sin(a) * 8)])
            }
        case .spotLight:
            let beam = p.cone(apex: CGPoint(x: 10, y: 4), base: CGRect(x: 2.75, y: 12.5, width: 14.5, height: 5))
            p.fill(beam, .light)
            p.stroke(p.oval(10, 15, 7.25, 2.5))
            p.line([(8.6, 6.5), (3.2, 14)])
            p.line([(11.4, 6.5), (16.8, 14)])
            p.dot(10, 4, 2.1)
        case .squareSpotLight:
            p.shade([(10, 4), (1.75, 14.5), (10, 18), (18.25, 14.5)], .light)
            p.face([(10, 11.5), (18.25, 14.5), (10, 17.75), (1.75, 14.5)], .light)
            p.line([(8.8, 6.2), (3.2, 13.2)])
            p.line([(11.2, 6.2), (16.8, 13.2)])
            p.dot(10, 4, 2.1)
        case .parallelLight:
            p.face([(10, 2), (17.75, 5.25), (10, 8.5), (2.25, 5.25)], .middle)
            p.rays()
        default:
            p.fill(p.oval(10, 5.25, 7.5, 3), .middle)
            p.stroke(p.oval(10, 5.25, 7.5, 3))
            p.rays()
        }
    }
}
/// Draws on a square of 20 by 20 points with Y down.
private struct Pen {
    enum Shade: CGFloat { case light = 0.1, middle = 0.28, dark = 0.55 }
    typealias P = (CGFloat, CGFloat)
    let c: CGContext

    func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil)
    }
    func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGPath {
        CGPath(rect: CGRect(x: x, y: y, width: width, height: height), transform: nil)
    }
    func barrel(left: CGFloat, right: CGFloat) -> CGPath {
        let whole = CGMutablePath(), strip = CGRect(x: left, y: 0, width: right - left, height: 20)
        whole.addRect(CGRect(x: 4.25, y: 5, width: 11.5, height: 10))
        let body = whole.union(oval(10, 5, 5.75, 2.25)).union(oval(10, 15, 5.75, 2.25))
        return left == 4.25
            ? body : body.subtracting(oval(10, 5, 5.75, 2.25)).intersection(CGPath(rect: strip, transform: nil))
    }
    func cone(apex: CGPoint, base: CGRect) -> CGPath {
        let side = CGMutablePath()
        side.addLines(between: [apex, CGPoint(x: base.maxX, y: base.midY), CGPoint(x: base.minX, y: base.midY)])
        side.closeSubpath()
        return side.union(CGPath(ellipseIn: base, transform: nil))
    }
    func fill(_ p: CGPath, _ s: Shade) {
        c.setFillColor(CGColor(gray: 0, alpha: s.rawValue))
        c.addPath(p)
        c.fillPath()
    }
    func fill(_ p: CGPath, _ s: Shade, without hole: CGPath) { fill(p.subtracting(hole), s) }
    func fill(_ p: CGPath, _ s: Shade, inside r: CGRect) { fill(p.intersection(CGPath(rect: r, transform: nil)), s) }
    func stroke(_ p: CGPath, dash: [CGFloat] = []) {
        c.setStrokeColor(CGColor(gray: 0, alpha: 1))
        c.setLineWidth(1.3)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        c.setLineDash(phase: 0, lengths: dash)
        c.addPath(p)
        c.strokePath()
    }
    private func path(_ p: [P], closed: Bool) -> CGPath {
        let m = CGMutablePath()
        m.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) })
        if closed { m.closeSubpath() }
        return m
    }
    func line(_ p: [P]) { stroke(path(p, closed: false)) }
    func shade(_ p: [P], _ s: Shade) { fill(path(p, closed: true), s) }
    func face(_ p: [P], _ s: Shade) {
        shade(p, s)
        stroke(path(p, closed: true))
    }
    func box(top: CGFloat, half: CGFloat, depth: CGFloat, height: CGFloat) {
        let left = 10 - half, right = 10 + half, side = top + depth, front = side + depth
        face([(10, top), (right, side), (10, front), (left, side)], .light)
        face([(left, side), (10, front), (10, front + height), (left, side + height)], .middle)
        face([(right, side), (10, front), (10, front + height), (right, side + height)], .dark)
    }
    func curve(from a: P, _ b: P, _ d: P, to e: P) {
        let m = CGMutablePath()
        m.move(to: CGPoint(x: a.0, y: a.1))
        m.addCurve(to: CGPoint(x: e.0, y: e.1), control1: CGPoint(x: b.0, y: b.1), control2: CGPoint(x: d.0, y: d.1))
        stroke(m)
    }
    func wave(_ y: CGFloat) {
        curve(from: (2, y + 1), (5, y - 3), (7, y - 1), to: (10, y + 0.5))
        curve(from: (10, y + 0.5), (13, y + 3), (15, y + 1.5), to: (18, y - 1))
    }
    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        fill(oval(x, y, r, r), .dark)
        stroke(oval(x, y, r, r))
    }
    func rays() {
        for (x, y) in [(CGFloat(4.5), CGFloat(15)), (10, 17.75), (15.5, 15)] { line([(x, y - 5), (x, y)]) }
    }
}
extension Kind {
    var glyph: Glyph {
        switch self {
        case .plane: .water
        case .light: .radialLight
        default: Glyph(rawValue: rawValue)!
        }
    }
}
extension LightKind {
    var glyph: Glyph { [.radialLight, .spotLight, .squareSpotLight, .parallelLight, .roundParallelLight][rawValue] }
}
extension Object { var glyph: Glyph { light?.kind.glyph ?? kind.glyph } }
