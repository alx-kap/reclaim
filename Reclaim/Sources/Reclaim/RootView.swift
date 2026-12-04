import AppKit
import SwiftUI
import ReclaimCore

struct RootView: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        if model.onboardingDone {
            MainView()
        } else {
            OnboardingView()
        }
    }
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case overview = "Overview", photos = "Photos", videos = "Shrink Videos", messages = "Messages", cleanup = "Clean Up Messages"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "chart.pie"
        case .photos: "photo.on.rectangle"
        case .videos: "film.stack"
        case .messages: "message"
        case .cleanup: "sparkles"
        }
    }
}

struct MainView: View {
    @Environment(AuditModel.self) private var model
    @State private var section: SidebarItem? = .overview
    @State private var videos = VideosModel()
    @State private var cleanup = MessagesCleanupModel()

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $section) { s in
                Label(s.rawValue, systemImage: s.symbol).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180)
            .safeAreaInset(edge: .bottom) { ScanStatusFooter().padding(10) }
        } detail: {
            switch section ?? .overview {
            case .overview: OverviewView(open: { section = $0 })
            case .photos: PhotosView()
            case .videos: VideosView(model: videos)
            case .messages: MessagesView()
            case .cleanup: MessagesCleanupView(cleanup: cleanup)
            }
        }
        .onAppear { model.start() }
        .toolbar {
            ToolbarItem {
                Button { exportAudit() } label: { Label("Export…", systemImage: "square.and.arrow.up") }
                    .help("Save the audit as Markdown and CSV files")
                    .disabled(model.photosBreakdown == nil && model.messagesBreakdown == nil)
            }
            ToolbarItem {
                Button {
                    model.refreshPermissions()
                    model.rescanPhotos()
                    model.rescanMessages()
                } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                .help("Check Photos and Messages again")
                .disabled(model.photosScan.isRunning || model.messagesScan.isRunning)
            }
        }
    }
}

extension MainView {
    /// Asks for a folder, writes the audit there and shows it in Finder.
    func exportAudit() {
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
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}

/// Scan progress in the sidebar.
struct ScanStatusFooter: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("Photos", model.photosScan, model.photos?.scannedAt)
            row("Messages", model.messagesScan, model.messages?.scannedAt)
            Text("Nothing is removed without your review.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ name: String, _ state: ScanState, _ date: Date?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            switch state {
            case .running(let text, let fraction):
                Text(text).font(.caption).lineLimit(2)
                if let fraction { ProgressView(value: fraction).controlSize(.small) }
                else { ProgressView().controlSize(.small) }
            case .failed(let e):
                Label("\(name): \(e)", systemImage: "exclamationmark.triangle").font(.caption).lineLimit(3)
            case .idle:
                if let date {
                    Text("\(name) checked \(date.formatted(.relative(presentation: .named)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
