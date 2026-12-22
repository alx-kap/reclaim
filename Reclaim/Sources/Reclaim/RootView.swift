import AppKit
import SwiftUI
import ReclaimCore

struct RootView: View {
    @Environment(AuditModel.self) private var model
    /// `--welcome` shows the welcome screen once more (for checking it); Continue then goes on as on a first run.
    @State private var forceWelcome = CommandLine.arguments.contains("--welcome")
    /// Decided once when the window appears; after that only Continue leaves the welcome screen,
    /// so allowing Photos doesn't jump past Messages and Contacts. Losing Photos brings it back.
    @State private var showsWelcome: Bool?
    @State private var arrivedFromWelcome = false
    /// The welcome screen stays on top for a moment after Continue, while the main window lays out.
    @State private var welcomeCovers = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The welcome screen stays until Photos is allowed: without it nearly every screen is empty.
    private var needsWelcome: Bool { forceWelcome || !model.onboardingDone || !model.hasPhotosAccess }

    var body: some View {
        let welcome = showsWelcome ?? needsWelcome
        ZStack {
            // The main window is built at once (not inside an animation, which would animate its
            // first layout: the sidebar settling, content sliding), then revealed from under the
            // welcome screen as that fades. Home's sections ease in meanwhile.
            if !welcome {
                MainView()
                    .environment(\.homeEntrance, arrivedFromWelcome)
            }
            if welcome || welcomeCovers {
                OnboardingView(onContinue: continueToApp)
                    .background(.background)
                    .transition(reduceMotion ? .opacity : .welcomeExit)
                    .zIndex(1)
            }
        }
        .onAppear { if showsWelcome == nil { showsWelcome = needsWelcome } }
        .onChange(of: model.hasPhotosAccess) { if !model.hasPhotosAccess { showsWelcome = true } }
    }

    private func continueToApp() {
        arrivedFromWelcome = true
        welcomeCovers = true
        forceWelcome = false
        showsWelcome = false
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.easeIn(duration: 0.3)) { welcomeCovers = false }
            // Later visits to Home show it at once.
            try? await Task.sleep(for: .seconds(2))
            arrivedFromWelcome = false
        }
    }
}

private extension AnyTransition {
    /// The welcome screen lifts slightly toward the viewer as it fades.
    static var welcomeExit: AnyTransition {
        .asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 1.03)))
    }
}

extension EnvironmentValues {
    /// Home eases its sections in (set when arriving from the welcome screen).
    @Entry var homeEntrance = false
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
            // Screens switch instantly, as in System Settings and Finder. (A crossfade showed
            // both pages, toolbar items and all, overlapping mid-switch.)
            .id(nav.section)
        }
        .onAppear {
            model.start()
            videos.cleanUpLeftovers()
            loadPhotoJobs()
        }
        // Groups follow the library: refreshed (from the cache, quickly) after each Photos scan.
        .onChange(of: model.photos?.scannedAt) { loadPhotoJobs() }
        .onChange(of: model.hasPhotosAccess) { loadPhotoJobs(); model.matchPhotos() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.checkAgain() } label: { Label("Check Again", systemImage: "arrow.clockwise") }
                    .help(lastChecked)
                    .disabled(model.photosScan.isRunning || model.messagesScan.isRunning)
            }
        }
    }

    /// The Photos jobs read the library, so they wait for access (or macOS asks on its own).
    private func loadPhotoJobs() {
        guard model.hasPhotosAccess else { return }
        videos.refresh()
        similar.load(from: model.photos)
        clutter.load(from: model.photos)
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

/// The sidebar: the system source list, so selection, keyboard navigation and the
/// Liquid Glass sidebar (macOS 26) all come from macOS.
struct Sidebar: View {
    @Binding var selection: SidebarItem?

    private let groups: [(title: String?, items: [SidebarItem])] = [
        (nil, [.home]),
        ("Free Up Space", [.videos, .similar, .clutter, .cleanup]),
        ("Your Storage", [.photos, .messages]),
        (nil, [.history]),
    ]

    var body: some View {
        List(selection: $selection) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                Section {
                    ForEach(group.items) { item in
                        Label(item.title, systemImage: item.symbol).tag(item)
                    }
                } header: {
                    if let title = group.title { Text(title) }
                }
            }
        }
        .listStyle(.sidebar)
    }
}
