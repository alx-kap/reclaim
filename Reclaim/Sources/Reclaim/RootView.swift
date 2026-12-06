import AppKit
import SwiftUI
import ReclaimCore

struct RootView: View {
    @Environment(AuditModel.self) private var model
    /// `--welcome` shows the welcome screen once more (for checking it); Continue then goes on as on a first run.
    @State private var forceWelcome = CommandLine.arguments.contains("--welcome")

    var body: some View {
        if model.onboardingDone && !forceWelcome {
            MainView()
        } else {
            OnboardingView(onContinue: { forceWelcome = false })
        }
    }
}

/// Sidebar destinations (docs/UI-OVERHAUL.md §3). Jobs first, then the storage views.
enum SidebarItem: String, CaseIterable, Identifiable {
    case home, videos, similar, clutter, cleanup, photos, messages, history
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .videos: "Make Videos Smaller"
        case .similar: "Similar Photos"
        case .clutter: "Clutter"
        case .cleanup: "Messages in Photos"
        case .photos: "Photos"
        case .messages: "Messages"
        case .history: "History"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .videos: "video"
        case .similar: "square.on.square"
        case .clutter: "tray.full"
        case .cleanup: "message"
        case .photos: "photo.on.rectangle"
        case .messages: "bubble.left.and.bubble.right"
        case .history: "clock"
        }
    }
}

/// Where the main window is, shared with the menu bar commands.
@MainActor @Observable
final class AppNavigation {
    var section: SidebarItem? = .home
    var showsICloudSheet = false
}

struct MainView: View {
    @Environment(AuditModel.self) private var model
    @Environment(AppNavigation.self) private var nav
    @Environment(VideosModel.self) private var videos
    @Environment(MessagesCleanupModel.self) private var cleanup
    @Environment(SimilarModel.self) private var similar
    @Environment(ClutterModel.self) private var clutter

    var body: some View {
        @Bindable var nav = nav
        NavigationSplitView {
            Sidebar(selection: $nav.section)
                .navigationSplitViewColumnWidth(min: 210, ideal: 240)
                .safeAreaInset(edge: .bottom) { ScanStatusFooter().padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m) }
        } detail: {
            Group {
                switch nav.section ?? .home {
                case .home: HomeView()
                case .videos: VideosView(model: videos)
                case .similar: SimilarPhotosView(model: similar)
                case .clutter: ClutterView(model: clutter)
                case .cleanup: MessagesCleanupView(cleanup: cleanup)
                case .photos: PhotosView()
                case .messages: MessagesView()
                case .history: HistoryView()
                }
            }
            // A short fade between screens instead of a hard cut.
            .id(nav.section)
            .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.18), value: nav.section)
        .navigationTitle("")
        .onAppear {
            model.start()
            videos.refresh()
            similar.load(from: model.photos)
            clutter.load(from: model.photos)
        }
        // Groups follow the library: refreshed (from the cache, quickly) after each Photos scan.
        .onChange(of: model.photos?.scannedAt) { similar.load(from: model.photos); clutter.load(from: model.photos) }
        .sheet(isPresented: $nav.showsICloudSheet) { CheckICloudSheet() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.checkAgain() } label: { Label("Check Again", systemImage: "arrow.clockwise") }
                    .help(lastChecked)
                    .disabled(model.photosScan.isRunning || model.messagesScan.isRunning)
            }
        }
    }

    private var lastChecked: String {
        let dates = [model.photos?.scannedAt, model.messages?.scannedAt].compactMap { $0 }
        guard let last = dates.min() else { return "Check Photos and Messages again" }
        return "Checked \(last.formatted(.relative(presentation: .named)))"
    }
}

extension AuditModel {
    /// Rescan everything (toolbar button and View → Check Again).
    func checkAgain() {
        refreshPermissions()
        refreshICloudQuota()
        rescanPhotos()
        rescanMessages()
    }

    /// Bytes deleted from Messages since the starting point, as this Mac sees it.
    func messagesDeletedBytes(gone: Set<String>) -> Int64 {
        // Before Messages is loaded "now" would read as 0 and everything would count as freed.
        guard let total = messagesBreakdown?.total.bytes else { return 0 }
        let goneBytes = (messages?.attachments ?? []).filter { gone.contains($0.guid) }.reduce(Int64(0)) { $0 + $1.bytes }
        let now = total - goneBytes
        return max(0, (savingsBaseline?.measuredBytes ?? now) - now)
    }
}

/// Asks for a folder, writes the audit there and shows it in Finder.
@MainActor
func exportAudit(_ model: AuditModel) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = "Export Here"
    panel.message = "summary.md has totals only (no names), for sharing. The CSV files are for you: conversations.csv includes names."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
        let folder = try model.export(to: url)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    } catch {
        NSAlert(error: error).runModal()
    }
}

/// Scan progress at the bottom of the sidebar; empty when nothing is running.
struct ScanStatusFooter: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            row("Photos", model.photosScan)
            row("Messages", model.messagesScan)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ name: String, _ state: ScanState) -> some View {
        switch state {
        case .running(let text, let fraction):
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(text).font(DS.Font.label).lineLimit(2)
                if let fraction { ProgressView(value: fraction).controlSize(.small) }
                else { ProgressView().controlSize(.small) }
            }
        case .failed(let e):
            Label("\(name): \(e)", systemImage: "exclamationmark.triangle").font(DS.Font.label).lineLimit(3)
        case .idle:
            EmptyView()
        }
    }
}

/// The sidebar: quiet icons, a soft selection fill and short fades instead of the stock source
/// list. Up/down arrows move the selection when the sidebar has focus.
struct Sidebar: View {
    @Binding var selection: SidebarItem?
    @FocusState private var focused: Bool

    private let groups: [(title: String?, items: [SidebarItem])] = [
        (nil, [.home]),
        ("Free Up Space", [.videos, .similar, .clutter, .cleanup]),
        ("Your Storage", [.photos, .messages]),
        (nil, [.history]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    if let title = group.title {
                        Text(title)
                            .font(DS.Font.sidebarSection)
                            .foregroundStyle(DS.Color.secondaryText)
                            .padding(.horizontal, DS.Space.m)
                            .padding(.top, DS.Space.xl)
                            .padding(.bottom, DS.Space.xs)
                    } else if index > 0 {
                        Spacer().frame(height: DS.Space.m)
                    }
                    ForEach(group.items) { item in
                        SidebarRow(item: item, isSelected: selection == item) { selection = item }
                    }
                }
            }
            .padding(.horizontal, DS.Space.s)
            .padding(.top, DS.Space.s)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onMoveCommand { direction in
            let all = groups.flatMap(\.items)
            guard let current = selection.flatMap({ all.firstIndex(of: $0) }) else { return }
            switch direction {
            case .up: selection = all[max(current - 1, 0)]
            case .down: selection = all[min(current + 1, all.count - 1)]
            default: break
            }
        }
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.m) {
                Image(systemName: item.symbol)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(isSelected ? Color.primary : DS.Color.secondaryText)
                    .frame(width: 22)
                Text(item.title)
                    .font(DS.Font.sidebarRow)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.Space.m)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.10) : hovering ? Color.primary.opacity(0.05) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.2), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
