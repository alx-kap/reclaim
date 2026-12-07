import SwiftUI

/// Liquid Glass (macOS 26+) with the pre-26 look as the fallback, so views don't need
/// availability checks. Every control is glass: buttons, segmented pickers, chips, badges over
/// photos. Content (cards, storage bars, status tags, charts) stays solid.
extension View {
    /// A capsule of glass behind a label or chip: badges over photos, toggle chips, the Start
    /// pill. `tint` colours the glass (selected / recommended); nil is clear glass.
    /// Before macOS 26: a solid capsule in `tint`, or `fallback` when there's no tint.
    /// Sets the text colour (white on tinted or dark capsules, the label colour on clear glass),
    /// so don't set one on the label.
    func glassCapsule(tint: Color? = nil, interactive: Bool = false,
                      fallback: Color = .black.opacity(0.55), fallbackText: Color = .white) -> some View {
        modifier(GlassCapsule(tint: tint, interactive: interactive, fallback: fallback, fallbackText: fallbackText))
    }

    /// A round control laid over a photo or video: glass on macOS 26, a dark circle before.
    /// Gives the label its foreground colour, so pass a plain `Image`.
    func floatingControl(size: CGFloat) -> some View {
        modifier(FloatingControl(size: size))
    }

    /// A group of rows or a card on the page. macOS 26: a soft fill with continuous corners,
    /// like System Settings' sections. Before: the window colour with a hairline border.
    func cardBackground() -> some View {
        modifier(CardBackground())
    }

    /// The screen's action bar at the bottom of a scroll view. On macOS 26 the page scrolls
    /// under it with the system's edge effect; before, it's the solid bar with a divider.
    func bottomActionBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        modifier(BottomActionBar(bar: bar()))
    }
}

private struct FloatingControl: ViewModifier {
    let size: CGFloat

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .foregroundStyle(.primary)
                .frame(width: size, height: size)
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            content
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(.black.opacity(0.5), in: Circle())
        }
    }
}

private struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: DS.Radius.group, style: .continuous)
        if #available(macOS 26, *) {
            content
                .background(Color(nsColor: .quaternarySystemFill))
                .clipShape(shape)
        } else {
            content
                .background(DS.Color.groupBackground)
                .clipShape(shape)
                .overlay { shape.strokeBorder(DS.Color.separator) }
        }
    }
}

private struct BottomActionBar<Bar: View>: ViewModifier {
    let bar: Bar

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            // Hard edge: the bar holds text and buttons, so the page must not show through.
            content.scrollEdgeEffectStyle(.hard, for: .bottom).safeAreaBar(edge: .bottom, spacing: 0) {
                PrimaryActionBar(background: false) { bar }
            }
        } else {
            VStack(spacing: 0) {
                content
                PrimaryActionBar { bar }
            }
        }
    }
}

private struct GlassCapsule: ViewModifier {
    let tint: Color?
    let interactive: Bool
    let fallback: Color
    let fallbackText: Color

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            var glass = Glass.regular
            if let tint { glass = glass.tint(tint) }
            if interactive { glass = glass.interactive() }
            return AnyView(content
                .foregroundStyle(tint == nil ? Color.primary : .white)
                .glassEffect(glass, in: Capsule()))
        } else {
            return AnyView(content
                .foregroundStyle(tint == nil ? fallbackText : .white)
                .background(tint ?? fallback, in: Capsule()))
        }
    }
}

/// A segmented control made of Liquid Glass: a recessed track with a glass thumb that slides
/// to the chosen option. VoiceOver and keyboard users get the system segmented picker
/// (`accessibilityRepresentation`). Before macOS 26 it is the system segmented picker.
struct GlassSegmentedPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var large = false

    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var thumb

    init(_ title: String, selection: Binding<Value>, options: [(value: Value, label: String)], large: Bool = false) {
        self.title = title
        self._selection = selection
        self.options = options
        self.large = large
    }

    var body: some View {
        if #available(macOS 26, *) {
            glass
        } else {
            systemPicker.controlSize(large ? .large : .regular)
        }
    }

    private var systemPicker: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @available(macOS 26, *)
    private var glass: some View {
        let height: CGFloat = large ? 34 : 28
        return GlassEffectContainer(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(options, id: \.value) { option in
                    let isOn = option.value == selection
                    Button {
                        withAnimation(.bouncy(duration: 0.35)) { selection = option.value }
                    } label: {
                        Text(option.label)
                            .font(.system(size: large ? 14 : 13, weight: isOn ? .semibold : .regular))
                            .foregroundStyle(isOn ? Color.primary : DS.Color.secondaryText)
                            .lineLimit(1)
                            .padding(.horizontal, large ? 16 : 12)
                            .frame(height: height - 6)
                            .contentShape(Capsule())
                            // The glass sits behind the label; only the chosen option has it, and
                            // the shared ID makes it slide from one option to the next.
                            .glassEffect(isOn ? .regular.interactive() : .identity, in: Capsule())
                            .glassEffectID(isOn ? "thumb" : "option-\(option.label)", in: thumb)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color(nsColor: .quaternarySystemFill), in: Capsule())
        }
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityRepresentation { systemPicker }
    }
}

extension GlassSegmentedPicker where Value: CaseIterable & Identifiable, Value.AllCases: RandomAccessCollection {
    /// All cases of an enum, labelled by `label`.
    init(_ title: String, selection: Binding<Value>, large: Bool = false, label: (Value) -> String) {
        self.init(title, selection: selection, options: Value.allCases.map { ($0, label($0)) }, large: large)
    }
}
