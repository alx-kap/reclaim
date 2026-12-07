import SwiftUI

/// The one big number a screen is about. `.stacked` puts the label above (Home),
/// `.inline` after it (job screens).
struct HeroNumber: View {
    enum Style { case stacked, inline }

    let value: String
    let label: String
    var style: Style = .stacked
    var tint: Color = .primary

    var body: some View {
        Group {
            switch style {
            case .stacked:
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(label).font(.system(size: 19)).foregroundStyle(DS.Color.secondaryText)
                    number(DS.Font.hero)
                }
            case .inline:
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    number(DS.Font.heroMedium)
                    Text(label).font(.system(size: 17)).foregroundStyle(DS.Color.secondaryText)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func number(_ font: Font) -> some View {
        Text(value).font(font).tracking(-1).monospacedDigit()
            .foregroundStyle(tint)
            .contentTransition(.numericText())
    }
}

/// A section title, with an optional trailing control ("Show All", a picker).
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(DS.Font.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: DS.Space.l)
            trailing
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) { self.init(title: title) { EmptyView() } }
}

/// A small capsule label for a row's state: "In Photos", "Keep", "Waiting for iCloud".
struct StatusTag: View {
    enum Kind { case info, neutral, pending, done }

    let text: String
    var kind: Kind = .neutral

    var body: some View {
        Text(text).font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(colors.fg)
            .background(colors.bg, in: Capsule())
    }

    private var colors: (fg: Color, bg: Color) {
        switch kind {
        case .info: (Color(light: 0x0052B0, dark: 0x9CC8FF), Color(light: 0xE3EEFF, dark: 0x1C3150))
        case .neutral: (Color(light: 0x48484D, dark: 0xC7C7CC), Color(light: 0xEFEFF2, dark: 0x3A3A3C))
        case .pending: (Color(light: 0x8A4B00, dark: 0xFFC069), Color(light: 0xFFF1E0, dark: 0x45300F))
        case .done: (DS.Color.freed, Color(light: 0xE6F4EA, dark: 0x173D22))
        }
    }
}

/// A coloured legend dot with a label, as used under storage bars.
struct LegendItem: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(text)
        }
        .font(.system(size: 14))
        .foregroundStyle(DS.Color.secondaryText)
    }
}

/// Lays children out left to right and wraps to a new line when they don't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = DS.Space.xl
    var lineSpacing: CGFloat = DS.Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map { $0.height }.reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : spacing + size.width
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let added = rows[rows.count - 1].indices.isEmpty ? size.width : spacing + size.width
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += added
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}

extension View {
    /// The one prominent action of a screen. Glass (tinted) on macOS 26.
    @ViewBuilder
    func primaryAction() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glassProminent).controlSize(.large)
        } else {
            buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    /// A prominent action that deletes something (orange, never the default colour).
    @ViewBuilder
    func destructiveAction() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glassProminent).controlSize(.large).tint(DS.Color.destructive)
        } else {
            buttonStyle(.borderedProminent).controlSize(.large).tint(DS.Color.destructive)
        }
    }

    /// Any other button next to a primary action. Clear glass on macOS 26.
    @ViewBuilder
    func secondaryAction() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glass).controlSize(.large)
        } else {
            buttonStyle(.bordered).controlSize(.large)
        }
    }

    /// A small button inside a panel or row (regular size). Clear glass on macOS 26.
    @ViewBuilder
    func inlineAction() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }
}

extension View {
    /// A details panel on the right. macOS 26: the system inspector (Liquid Glass). Before: a
    /// panel that slides in, because there the system inspector drew its scrolling content about
    /// 52 pt away from where clicks and hover land (the toolbar's height).
    @ViewBuilder
    func sidePanel<Panel: View>(isPresented: Binding<Bool>, width: CGFloat = 320,
                                @ViewBuilder content: () -> Panel) -> some View {
        if #available(macOS 26, *) {
            // The page may shrink to make room; otherwise the inspector runs past the window.
            frame(minWidth: 0, maxWidth: .infinity).inspector(isPresented: isPresented) {
                content().inspectorColumnWidth(min: width - 40, ideal: width, max: width + 120)
            }
        } else {
            legacySidePanel(isPresented: isPresented, width: width, content: content)
        }
    }

    private func legacySidePanel<Panel: View>(isPresented: Binding<Bool>, width: CGFloat,
                                              @ViewBuilder content: () -> Panel) -> some View {
        let panel = content()
        let open = isPresented.wrappedValue
        // The content gives up the panel's width (padding), and the panel is laid over that strip
        // at the trailing edge, so nothing can push it past the window.
        return self
            .padding(.trailing, open ? width + 1 : 0)
            .clipped()
            .overlay(alignment: .trailing) {
                if open {
                    HStack(spacing: 0) {
                        Divider()
                        panel
                            .frame(width: width)
                            .frame(maxHeight: .infinity)
                            .background(DS.Color.groupBackground.opacity(0.5))
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        .animation(.easeOut(duration: 0.22), value: isPresented.wrappedValue)
    }
}

extension View {
    /// Fades and rises into place, `step` beats after `start` (seconds after the screen appears).
    func entrance(_ appeared: Bool, step: Int, start: Double = 0.1, reduceMotion: Bool) -> some View {
        opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 16)
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.6).delay(start + Double(step) * 0.1), value: appeared)
    }
}
