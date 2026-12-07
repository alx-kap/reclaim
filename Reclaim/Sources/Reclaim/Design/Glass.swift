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

/// A segmented control made of Liquid Glass: a recessed track with one glass thumb that slides
/// to the chosen option. VoiceOver reads it as a group of buttons, the chosen one marked
/// selected. (An `accessibilityRepresentation` with the system picker reported frames that
/// didn't match the drawn options.) Before macOS 26 it is the system segmented picker.
struct GlassSegmentedPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var large = false
    /// For a choice that swaps a lot of content: the thumb slides first and the selection
    /// changes (without animation) once the slide is mostly done, so rebuilding the content
    /// doesn't stall the slide.
    var deferCommit = false

    @Environment(\.isEnabled) private var isEnabled
    @Namespace private var thumb
    /// Where the thumb is while a deferred change is on its way.
    @State private var pending: Value?

    init(_ title: String, selection: Binding<Value>, options: [(value: Value, label: String)],
         large: Bool = false, deferCommit: Bool = false) {
        self.title = title
        self._selection = selection
        self.options = options
        self.large = large
        self.deferCommit = deferCommit
    }

    private var shown: Value { pending ?? selection }

    private func choose(_ value: Value) {
        let slide = Animation.spring(response: 0.38, dampingFraction: 0.78)
        guard deferCommit else {
            withAnimation(slide) { selection = value }
            return
        }
        withAnimation(slide) { pending = value }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard pending == value else { return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                selection = value
                pending = nil
            }
        }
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
        return HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == shown
                Button {
                    choose(option.value)
                } label: {
                    Text(option.label)
                        .font(.system(size: large ? 14 : 13, weight: isOn ? .semibold : .regular))
                        .foregroundStyle(isOn ? Color.primary : DS.Color.secondaryText)
                        .lineLimit(1)
                        .padding(.horizontal, large ? 16 : 12)
                        .frame(height: height - 6)
                        .contentShape(Capsule())
                        // Each option marks where the thumb goes when it's chosen.
                        .matchedGeometryEffect(id: option.value, in: thumb, isSource: true)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? [.isSelected] : [])
            }
        }
        // One glass thumb behind the labels. It takes the chosen option's frame, so changing the
        // selection slides (and stretches) the same piece of glass across, rather than one
        // option's glass vanishing and the next one's appearing.
        .background {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular.interactive(), in: Capsule())
                .matchedGeometryEffect(id: shown, in: thumb, isSource: false)
        }
        .padding(3)
        .background(Color(nsColor: .quaternarySystemFill), in: Capsule())
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension GlassSegmentedPicker where Value: CaseIterable & Identifiable, Value.AllCases: RandomAccessCollection {
    /// All cases of an enum, labelled by `label`.
    init(_ title: String, selection: Binding<Value>, large: Bool = false, label: (Value) -> String) {
        self.init(title, selection: selection, options: Value.allCases.map { ($0, label($0)) }, large: large)
    }
}
