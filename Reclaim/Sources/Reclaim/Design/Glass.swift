import SwiftUI

/// Liquid Glass (macOS 26+) with the pre-26 look as the fallback, so views don't need
/// availability checks. Glass is for controls that float over content (photos, video, a
/// scrolling page), never for the content itself: cards and storage bars stay solid.
extension View {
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
