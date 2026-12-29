import SwiftUI
import TalusCore

/// The sizes that every bar and panel shares.
enum Size {
    static let label: CGFloat = 96, number: CGFloat = 56, bar: CGFloat = 44, button: CGFloat = 32, margin: CGFloat = 16
}
/// One setting: its name in a column of fixed width, and its control in the space that is left.
struct Row<C: View>: View {
    let label: String
    @ViewBuilder var control: C
    init(_ l: String, @ViewBuilder _ c: () -> C) {
        label = l
        control = c()
    }
    var body: some View {
        if label.isEmpty {
            control
        } else {
            HStack(spacing: 8) {
                Text(label).lineLimit(1).minimumScaleFactor(0.8).frame(width: Size.label, alignment: .leading)
                    .accessibilityHidden(true)
                control.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(minHeight: 24)
        }
    }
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
                .foregroundStyle(on ? Color.accentColor : .primary)
                .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle()).opacity(enabled ? 1 : 0.35)
                .onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
        }
        private var fill: Color {
            if on { return .accentColor.opacity(0.18) }
            return .primary.opacity(c.isPressed ? 0.14 : hover && enabled ? 0.07 : 0)
        }
    }
}
/// An icon in a bar. Its name shows when the pointer rests on it.
struct ToolButton: View {
    let name: String, icon: Image
    var on = false, height = Size.button
    let act: () -> Void
    init(_ n: String, _ i: Image, on: Bool = false, height: CGFloat = Size.button, _ a: @escaping () -> Void) {
        name = n
        icon = i
        self.on = on
        self.height = height
        act = a
    }
    var body: some View {
        Button(action: act) { icon }.buttonStyle(ToolStyle(on: on, height: height)).help(name).accessibilityLabel(name)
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
            Text(name).font(.system(size: 11)).foregroundStyle(chosen ? .primary : .secondary).lineLimit(1)
                .minimumScaleFactor(0.85)
        }.frame(width: size).contentShape(Rectangle()).onHover { hover = $0 }
            .animation(.easeOut(duration: 0.15), value: hover).accessibilityElement(children: .combine)
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
