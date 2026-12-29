import SwiftUI
import TalusCore

// The design system in numbers. docs/design-system.md says when to use each one,
// and scripts/check-style.sh fails when another file brings its own.

/// Every gap is one of these steps. The hairline is not a gap: it keeps the border of a field from being cut off.
enum Space {
    static let hairline: CGFloat = 1
    static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32,
        xxxl: CGFloat = 48
}
/// The sizes that bars, rows and panels share.
enum Size {
    static let control = Space.xl, button = Space.xxl, bar = Space.xxxl, mark = Space.s
    static let label: CGFloat = 96, shortLabel: CGFloat = 64, number: CGFloat = 56, axis: CGFloat = 48
    static let panel: CGFloat = 320, sheet: CGFloat = 480, tile: CGFloat = 56, bigTile: CGFloat = 80
}
/// A corner inside another one is smaller by the gap between them.
enum Radius {
    static let small: CGFloat = 4, medium: CGFloat = 8, large: CGFloat = 16
}
/// How strongly the states of a control show.
enum Shade {
    static let hover = 0.08, pressed = 0.16, on = 0.24, disabled = 0.4
}
/// How far a part stands above what is behind it.
enum Lift: Int {
    case flat, raised, floating
    var shade: Double { [0, 0.16, 0.24][rawValue] }
    var blur: CGFloat { [0, Space.s, Space.l][rawValue] }
    var drop: CGFloat { [0, Space.xs, Space.s][rawValue] }
}
/// Four styles, each from a text style of macOS. Everything else is body text.
extension Font {
    /// 15 on 20 points: names a sheet or a popover.
    static let dialogTitle = title3.weight(.semibold)
    /// 13 on 16 points: names a part of a panel.
    static let heading = headline
    /// 11 on 14 points: names of tiles, hints and notes.
    static let small = subheadline
    static let symbol = system(size: 13)
}
extension Animation {
    static let quick = easeOut(duration: 0.15)
}
/// Each color means one thing. The accent color means chosen or on.
extension Color {
    static let keyframe = orange, guide = yellow, danger = red, warning = orange, done = green
    static let axes = [red, green, blue]
    static let sunlight = yellow
}
extension View {
    func lift(_ l: Lift) -> some View { shadow(color: .black.opacity(l.shade), radius: l.blur, y: l.drop) }
    /// The surface of a control that floats over the picture.
    @ViewBuilder func glass(_ shape: some Shape) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background { shape.fill(.regularMaterial).lift(.floating) }
        }
    }
}
/// One setting: its name, and its control in the space that is left. The names share a least width, so sliders line up.
struct Row<C: View>: View {
    let label: String, least: CGFloat
    @ViewBuilder var control: C
    init(_ l: String, least: CGFloat = Size.label, @ViewBuilder _ c: () -> C) {
        label = l
        self.least = least
        control = c()
    }
    var body: some View {
        if label.isEmpty {
            control
        } else {
            LabeledContent {
                control.frame(maxWidth: .infinity, alignment: .trailing).padding(
                    .vertical, Space.hairline)
            } label: {
                Text(label).lineLimit(1).fixedSize().frame(minWidth: least, alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
    }
}
extension View {
    /// Menus that look like the buttons beside them. In a form, macOS draws a menu alone as text.
    func asButtons() -> some View {
        ControlGroup { self }.fixedSize().frame(maxWidth: .infinity, alignment: .leading)
    }
    /// Tabs as wide as what is below them.
    @ViewBuilder func wide() -> some View {
        if #available(macOS 26, *) { buttonSizing(.flexible) } else { self }
    }
}
/// The settings of a panel, an editor or a sheet, drawn as macOS draws them.
struct Fields<C: View>: View {
    /// macOS leaves 10 points around the cards of an inspector and 20 around those of a window.
    /// The margin moves them onto the scale, in line with what is above them.
    enum Place: CGFloat { case inspector = 2, editor = -4, sheet = 4 }
    let place: Place
    @ViewBuilder var content: C
    init(_ p: Place, @ViewBuilder _ c: () -> C) {
        place = p
        content = c()
    }
    var body: some View {
        Form { content }.formStyle(.grouped).textFieldStyle(.roundedBorder)
            .controlSize(place == .sheet ? .regular : .small)
            .contentMargins(.horizontal, place.rawValue, for: .scrollContent)
            .contentMargins(.vertical, place == .inspector ? 2 : -4, for: .scrollContent)
    }
}
/// A flat button that answers to the pointer. The small one is round and sits inside a bar or a card.
struct ToolStyle: ButtonStyle {
    var on = false, height = Size.button
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, on: on, height: height) }

    private struct Face: View {
        let c: Configuration, on: Bool, height: CGFloat
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let small = height < Size.button
            let shape = RoundedRectangle(cornerRadius: small ? height / 2 : Radius.medium, style: .continuous)
            c.label.font(.symbol).imageScale(small ? .medium : .large).padding(
                .horizontal, height == Size.button ? Space.s : 0
            )
            .frame(minWidth: height, minHeight: height, maxHeight: height)
            .background(fill, in: shape).contentShape([.interaction, .focusEffect], shape)
            .opacity(enabled ? 1 : Shade.disabled)
            .onHover { hover = $0 }.animation(.quick, value: hover)
        }
        private var fill: Color {
            if c.isPressed { return .primary.opacity(Shade.pressed) }
            if on { return .accentColor.opacity(Shade.on) }
            return .primary.opacity(hover && enabled ? Shade.hover : 0)
        }
    }
}
/// A preview with its name, for every library.
struct Tile: View {
    let name: String, key: String, size: CGFloat, chosen: Bool, scene: () -> Scene
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var still
    init(_ n: String, _ k: String, _ s: CGFloat = Size.tile, chosen: Bool = false, _ f: @escaping () -> Scene) {
        name = n
        key = k
        size = s
        self.chosen = chosen
        scene = f
    }
    /// The columns of a library with tiles of this size.
    static func columns(_ s: CGFloat) -> [GridItem] {
        [GridItem(.adaptive(minimum: s), spacing: Space.m, alignment: .top)]
    }
    var body: some View {
        VStack(spacing: Space.s) {
            Thumb(key, size, scene).overlay {
                RoundedRectangle(cornerRadius: Radius.medium + Space.xs, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2).padding(-Space.xs).opacity(chosen ? 1 : 0)
            }.lift(hover ? .raised : .flat).scaleEffect(hover && !still ? 1.04 : 1)
            Text(name).font(.small).foregroundStyle(chosen ? .primary : .secondary).lineLimit(2)
                .multilineTextAlignment(.center)
        }.frame(width: size).contentShape(Rectangle()).onHover { hover = $0 }
            .animation(.quick, value: hover).accessibilityElement(children: .combine)
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
