import AppKit
import Observation
import SwiftUI
import ReclaimCore

/// Messages in Photos: Reclaim says which Messages attachments are already in Photos; the user
/// deletes them in System Settings' own Messages list, which the list here mirrors (same order,
/// names and sizes). Reclaim watches Messages and drops rows as they're deleted. It never
/// deletes anything (CLAUDE.md → Messages: read-only).
@MainActor @Observable
final class MessagesCleanupModel {
    /// Attachments deleted since the last full scan (seen by the live watcher).
    private(set) var gone: Set<String> = []
    private(set) var watching = false
    private var task: Task<Void, Never>?
    private var watchedScan: Date?

    func watch(_ model: AuditModel) {
        guard let m = model.messages, watchedScan != m.scannedAt || task == nil else { return }
        task?.cancel()
        watchedScan = m.scannedAt
        gone = []
        let guids = Set(m.attachments.filter(\.isOnDisk).map(\.guid))
        task = Task { [weak self] in
            for await present in MessagesPresence.watch(guids) {
                self?.watching = true
                self?.gone = guids.subtracting(present)
            }
        }
        if model.savingsBaseline == nil { model.setBaselineNow() }
    }

    func stop() { task?.cancel(); task = nil; watching = false }
}

private let storageSettingsURL = URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!

struct MessagesCleanupView: View {
    @Environment(AuditModel.self) private var model
    @Bindable var cleanup: MessagesCleanupModel

    var body: some View {
        Group {
            if model.messages == nil && model.fullDiskAccess != .granted {
                PermissionNeeded(title: "Full Disk Access needed",
                                 message: "To read a copy of your Messages database, turn on Reclaim in System Settings → Privacy & Security → Full Disk Access. Reclaim never changes Messages.",
                                 button: "Open Settings") { NSWorkspace.shared.open(FullDiskAccess.settingsURL) }
            } else if model.messages == nil {
                LoadingState(text: "Reading Messages…")
            } else if model.matchScan.isRunning && model.photoMatches.isEmpty {
                LoadingState(text: "Comparing Messages with your Photos library…")
            } else {
                CleanupJob(cleanup: cleanup)
            }
        }
        .onAppear { cleanup.watch(model) }
        .onChange(of: model.messages?.scannedAt) { cleanup.watch(model) }
    }
}

/// The screen itself, on the shared job layout (docs/UI-OVERHAUL.md §5).
private struct CleanupJob: View {
    @Environment(AuditModel.self) private var model
    @Environment(AppNavigation.self) private var nav
    let cleanup: MessagesCleanupModel
    @State private var onlyInPhotos = false
    @State private var openedSettings = false
    @State private var showHow = false
    @State private var comparing: (AttachmentRecord, PhotosMatcher.Match)?

    private var inPhotos: Set<Int64> { Set(model.photoMatches.keys) }
    private var attachments: [AttachmentRecord] { model.messages?.attachments ?? [] }

    var body: some View {
        let videos = MessagesCleanupList.safeTotals(attachments: attachments, inPhotos: inPhotos, gone: cleanup.gone, kind: .video)
        let rows = MessagesCleanupList.rows(attachments: attachments, inPhotos: inPhotos, gone: cleanup.gone)
        let safeCount = rows.filter { $0.status == .safe }.count
        JobScreen(title: "Messages in Photos", heroValue: DS.size(videos.bytes),
                  heroLabel: "in \(videos.count.formatted()) videos you also have in Photos") {
            DeletedCounter(gone: cleanup.gone)
        } content: {
            VStack(alignment: .leading, spacing: 36) {
                steps
                list(rows, safeCount: safeCount)
                PhotosPass()
            }
        } actions: {
            Text("\(safeCount) of \(rows.count) marked In Photos").foregroundStyle(DS.Color.secondaryText)
            Spacer()
            Button("Open Storage Settings") { openSettings() }.primaryAction()
        }
        .sheet(isPresented: Binding(get: { comparing != nil }, set: { if !$0 { comparing = nil } })) {
            if let (a, m) = comparing { MatchCompareSheet(attachment: a, match: m) }
        }
    }

    private var steps: some View {
        GroupedRows {
            StepRow(number: 1, title: "Open the Messages list in Storage settings", isDone: openedSettings, isCurrent: !openedSettings) {
                Button("Open Settings") { openSettings() }.secondaryAction()
            }
            GroupDivider()
            StepRow(number: 2, title: "Delete the videos marked In Photos", isCurrent: openedSettings) {
                Button("Show Me") { showHow = true }.secondaryAction()
                    .popover(isPresented: $showHow, arrowEdge: .leading) { HowToDelete() }
            }
            GroupDivider()
            StepRow(number: 3, title: "Watch iCloud free space") {
                if let gain = model.freeSpaceLog.gainBytes, gain > 0, let since = model.freeSpaceLog.first?.date {
                    Text("+\(DS.size(gain)) since \(since.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(DS.Font.bodyStrong).foregroundStyle(DS.Color.freed).monospacedDigit()
                } else if let free = model.icloudFreeBytes {
                    Text("\(DS.size(free)) free").font(DS.Font.body).foregroundStyle(DS.Color.secondaryText).monospacedDigit()
                }
            }
        }
    }

    private func list(_ rows: [MessagesCleanupList.Row], safeCount: Int) -> some View {
        let shown = onlyInPhotos ? rows.filter { $0.status == .safe } : rows
        let chats = Dictionary((model.messages?.conversations ?? []).map { ($0.rowID, $0) }, uniquingKeysWith: { a, _ in a })
        return VStack(alignment: .leading, spacing: DS.Space.m) {
            SectionHeader(title: "Largest in Messages") {
                Picker("Show", selection: $onlyInPhotos) {
                    Text("All").tag(false)
                    Text("In Photos").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            GroupedRows {
                LazyVStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, row in
                        if i > 0 { GroupDivider(inset: 96) }
                        AttachmentRow(row: row, conversation: row.attachment.chatRowID.flatMap { chats[$0] }.map(model.title(for:))) {
                            if let m = model.photoMatches[row.attachment.rowID] { comparing = (row.attachment, m) }
                        }
                    }
                }
            }
            .animation(.snappy, value: shown.map(\.id))
        }
    }

    private func openSettings() {
        NSWorkspace.shared.open(storageSettingsURL)
        openedSettings = true
    }
}

/// One row as System Settings lists it (its name and size), with who sent it and whether it's in Photos.
private struct AttachmentRow: View {
    let row: MessagesCleanupList.Row
    let conversation: String?
    let compare: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: compare) {
            HStack(spacing: 14) {
                AttachmentThumb(path: row.attachment.path, kind: row.attachment.kind, size: 44, width: 64, cornerRadius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name).font(.system(size: 15, weight: .medium)).lineLimit(1)
                        .foregroundStyle(row.status == .safe ? Color.primary : DS.Color.secondaryText)
                    Text(detail).font(.system(size: 14)).foregroundStyle(DS.Color.secondaryText).lineLimit(1)
                }
                Spacer(minLength: DS.Space.l)
                Text(row.size).font(DS.Font.body).monospacedDigit()
                tag.frame(minWidth: 96, alignment: .trailing)
            }
            .padding(.horizontal, DS.Space.l).padding(.vertical, 10)
            .contentShape(Rectangle())
            .background(hovering && row.status == .safe ? DS.Color.hover : .clear)
        }
        .buttonStyle(.plain)
        .disabled(row.status != .safe)
        .onHover { hovering = $0 }
        .help(row.status == .safe ? "Compare with the copy in Photos" : "")
    }

    private var detail: String {
        [conversation, row.attachment.date?.formatted(date: .abbreviated, time: .omitted)].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var tag: some View {
        switch row.status {
        case .safe: StatusTag(text: "In Photos", kind: .info)
        case .keep: StatusTag(text: "Keep").help("Only in Messages")
        case .unsure: StatusTag(text: "Keep", kind: .pending)
            .help("Another item has the same name and size, and only one is in Photos")
        }
    }
}

/// Step 2's "Show Me": where the list is and what deleting there does.
private struct HowToDelete: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("In Storage settings").font(DS.Font.headline)
            Label("Click ⓘ next to Messages.", systemImage: "1.circle")
            Label("⌘-click the rows marked In Photos here. Same order, names and sizes.", systemImage: "2.circle")
            Label("Click Delete.", systemImage: "3.circle")
            Text("This deletes them from iCloud and all your devices, for good. Your texts stay.")
                .foregroundStyle(DS.Color.warning).padding(.top, 4)
        }
        .font(DS.Font.body)
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 380, alignment: .leading)
    }
}

/// Bytes deleted from Messages since the starting point, live (this Mac's view).
private struct DeletedCounter: View {
    @Environment(AuditModel.self) private var model
    let gone: Set<String>

    var body: some View {
        let freed = model.messagesDeletedBytes(gone: gone)
        VStack(alignment: .trailing, spacing: 2) {
            Text(DS.size(freed)).font(.system(size: 28, weight: .bold)).monospacedDigit()
                .foregroundStyle(freed > 0 ? DS.Color.freed : Color.primary)
                .contentTransition(.numericText()).animation(.smooth, value: freed)
            Text("deleted since \(model.savingsBaseline?.takenAt.formatted(date: .abbreviated, time: .omitted) ?? "today")")
                .font(.system(size: 14)).foregroundStyle(DS.Color.secondaryText)
        }
        .fixedSize()
        .contextMenu { Button("Start Counting From Now") { model.setBaselineNow() } }
    }
}

/// Photos are many small items spread over conversations: a second, optional pass.
private struct PhotosPass: View {
    @Environment(AuditModel.self) private var model
    @State private var open = false

    var body: some View {
        let photos = MessagesCleanupList.safeTotals(attachments: model.messages?.attachments ?? [], inPhotos: Set(model.photoMatches.keys),
                                                    kind: .image)
        if photos.count > 0 {
            DisclosureGroup(isExpanded: $open) {
                GroupedRows {
                    ForEach(Array(topConversations().enumerated()), id: \.element.0.rowID) { i, item in
                        if i > 0 { GroupDivider() }
                        HStack {
                            Text(model.title(for: item.0)).lineLimit(1)
                            Spacer()
                            Text("\(item.2.formatted()) · \(DS.size(item.1))").monospacedDigit().foregroundStyle(DS.Color.secondaryText)
                        }
                        .font(DS.Font.body)
                        .padding(.horizontal, DS.Space.l).padding(.vertical, 10)
                    }
                }
                .padding(.top, DS.Space.m)
                .help("In Messages, open a conversation's details, then Photos, and delete the ones you have in Photos.")
            } label: {
                Text("Also \(DS.size(photos.bytes)) in \(photos.count.formatted()) photos that are already in Photos")
                    .font(DS.Font.headline)
            }
        }
    }

    private func topConversations() -> [(ConversationRecord, Int64, Int)] {
        var by: [Int64: (Int64, Int)] = [:]
        for a in model.messages?.attachments ?? [] where a.kind == .image && model.photoMatches[a.rowID] != nil {
            if let c = a.chatRowID { by[c, default: (0, 0)].0 += a.bytes; by[c, default: (0, 0)].1 += 1 }
        }
        let chats = Dictionary((model.messages?.conversations ?? []).map { ($0.rowID, $0) }, uniquingKeysWith: { a, _ in a })
        return by.compactMap { k, v in chats[k].map { ($0, v.0, v.1) } }.sorted { $0.1 > $1.1 }.prefix(8).map { $0 }
    }
}
