import SwiftUI
import TalusCore

/// The sizes that every bar and panel shares.
enum Size {
    static let label: CGFloat = 96, number: CGFloat = 56, bar: CGFloat = 44, button: CGFloat = 32, margin: CGFloat = 16
}
extension View {
    /// The surface of a control that floats over the picture.
    @ViewBuilder func glass(_ shape: some Shape) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape).shadow(color: .black.opacity(0.2), radius: 6, y: 2)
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
                control.frame(maxWidth: .infinity, alignment: .trailing)
            } label: {
                Text(label).lineLimit(1).fixedSize().frame(minWidth: least, alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
    }
}
/// The settings of a panel or an editor, drawn as macOS draws them.
struct Fields<C: View>: View {
    @ViewBuilder var content: C
    var body: some View { Form { content }.formStyle(.grouped).controlSize(.small) }
}
/// A flat button that answers to the pointer: for the bars around the picture.
struct ToolStyle: ButtonStyle {
    var on = false, height = Size.button
    func makeBody(configuration c: Configuration) -> some View { Face(c: c, on: on, height: height) }

    private struct Face: View {
        let c: Configuration, on: Bool, height: CGFloat
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            c.label.font(.system(size: 13)).imageScale(.large).padding(.horizontal, 7)
                .frame(minWidth: height, minHeight: height, maxHeight: height)
                .foregroundStyle(.primary)
                .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle()).opacity(enabled ? 1 : 0.35)
                .onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
        }
        private var fill: Color {
            if on { return .accentColor.opacity(0.3) }
            return .primary.opacity(c.isPressed ? 0.14 : hover && enabled ? 0.07 : 0)
        }
    }
}
/// A preview with its name, for every library.
struct Tile: View {
    let name: String, key: String, size: CGFloat, chosen: Bool, scene: () -> Scene
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var still
    init(_ n: String, _ k: String, _ s: CGFloat = 64, chosen: Bool = false, _ f: @escaping () -> Scene) {
        name = n
        key = k
        size = s
        self.chosen = chosen
        scene = f
    }
    var body: some View {
        VStack(spacing: 6) {
            Thumb(key, size, scene).overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(-3).opacity(chosen ? 1 : 0)
            }.shadow(color: .black.opacity(hover ? 0.25 : 0), radius: 4, y: 2).scaleEffect(hover && !still ? 1.04 : 1)
            Text(name).font(.subheadline).foregroundStyle(chosen ? .primary : .secondary).lineLimit(1)
        }.frame(width: size).contentShape(Rectangle()).onHover { hover = $0 }
            .animation(.easeOut(duration: 0.15), value: hover).accessibilityElement(children: .combine)
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
