import SwiftUI

/// The shared layout of every "Free Up Space" job (docs/UI-OVERHAUL.md §5): title and hero
/// number, optional controls on the right, the review content, one action bar at the bottom,
/// and an optional inspector for the details.
struct JobScreen<Controls: View, Content: View, Inspector: View, Actions: View>: View {
    let title: String
    let heroValue: String
    let heroLabel: String
    var heroTint: Color = .primary
    /// nil: the screen has no inspector and no toolbar button for it.
    var showsInspector: Binding<Bool>?
    @ViewBuilder var controls: Controls
    @ViewBuilder var content: Content
    @ViewBuilder var inspector: Inspector
    @ViewBuilder var actions: Actions

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(DS.Font.title).lineLimit(1).accessibilityAddTraits(.isHeader)
            HeroNumber(value: heroValue, label: heroLabel, style: .inline, tint: heroTint)
        }
        .fixedSize()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.section) {
                // Controls sit beside the title when there's room, under it when the inspector
                // or a narrow window takes the space; the title never wraps.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .bottom, spacing: DS.Space.xl) {
                        titleBlock
                        Spacer(minLength: DS.Space.l)
                        controls
                    }
                    VStack(alignment: .leading, spacing: DS.Space.l) {
                        titleBlock
                        controls
                    }
                }
                content
            }
            .padding(.horizontal, DS.Space.page)
            .padding(.top, DS.Space.xxl)
            .padding(.bottom, DS.Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .bottomActionBar { actions }
        .sidePanel(isPresented: showsInspector ?? .constant(false), width: 300) {
            inspector
        }
        .toolbar {
            if let showsInspector {
                ToolbarItem(placement: .primaryAction) {
                    Button { showsInspector.wrappedValue.toggle() } label: {
                        Label("Details", systemImage: "info.circle")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show details")
                }
            }
        }
    }
}

extension JobScreen where Inspector == EmptyView {
    init(title: String, heroValue: String, heroLabel: String, heroTint: Color = .primary,
         @ViewBuilder controls: () -> Controls, @ViewBuilder content: () -> Content,
         @ViewBuilder actions: () -> Actions) {
        self.init(title: title, heroValue: heroValue, heroLabel: heroLabel, heroTint: heroTint, showsInspector: nil,
                  controls: controls, content: content, inspector: { EmptyView() }, actions: actions)
    }
}

/// The bar at the bottom of a job: a short summary on the left, the screen's actions on the right.
struct PrimaryActionBar<Content: View>: View {
    /// false when the bar floats over a scroll view on macOS 26 (`bottomActionBar`).
    var background = true
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: DS.Space.l) { content }
            .font(DS.Font.body)
            .padding(.leading, DS.Space.page)
            .padding(.trailing, DS.Space.xl)
            .frame(height: 68)
            .frame(maxWidth: .infinity)
            .background(background ? AnyShapeStyle(.bar) : AnyShapeStyle(.clear))
            .overlay(alignment: .top) { if background { Divider() } }
    }
}

/// What a job shows when it has finished: the space freed, in green, and what to do next.
struct DoneState<Actions: View>: View {
    let freed: String
    let detail: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72)).foregroundStyle(.white, DS.Color.freed)
                .accessibilityHidden(true)
            Text("\(freed) freed").font(.system(size: 56, weight: .bold)).tracking(-1)
                .foregroundStyle(DS.Color.freed)
            Text(detail).font(.system(size: 17)).foregroundStyle(DS.Color.secondaryText)
            HStack(spacing: DS.Space.m) { actions }.padding(.top, 10)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .accessibilityElement(children: .contain)
    }
}
