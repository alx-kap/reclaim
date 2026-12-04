import AppKit
import SwiftUI
import ReclaimCore

/// Guided deletion (M2): the user deletes in Messages; Reclaim tracks what's gone.
struct ChecklistView: View {
    @Environment(AuditModel.self) private var model
    @State private var showing: CleanupItem?

    private var open: [CleanupItem] { model.checklist.filter { $0.doneAt == nil } }
    private var done: [CleanupItem] { model.checklist.filter { $0.doneAt != nil } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Checklist").font(.largeTitle.bold())
                    Spacer()
                    Button("Check Again", systemImage: "arrow.clockwise") { model.rescanMessages() }
                        .disabled(model.messagesScan.isRunning)
                }
                if model.checklist.isEmpty {
                    ContentUnavailableView("Nothing on your checklist", systemImage: "checklist",
                                           description: Text("Add suggestions from a conversation in Messages."))
                        .frame(maxWidth: .infinity, minHeight: 300)
                } else {
                    totals
                    ForEach(open) { ChecklistCard(item: $0, show: { showing = $0 }) }
                    if !done.isEmpty {
                        Text("Done").font(.headline).padding(.top, 8)
                        ForEach(done) { ChecklistCard(item: $0, show: { showing = $0 }) }
                    }
                }
            }
            .padding(24)
            .animation(.default, value: model.checklist)
        }
        .sheet(item: $showing) { ChecklistItemsSheet(item: $0) }
    }

    private var totals: some View {
        let ps = model.checklist.map { $0.progress(present: model.presentAttachmentGUIDs) }
        let freed = ps.reduce(0) { $0 + $1.removedBytes }
        let planned = model.checklist.reduce(0) { $0 + $1.plannedBytes }
        return HStack(spacing: 12) {
            StatTile(label: "Freed", value: bytes(freed), detail: "of \(bytes(planned)) planned")
            StatTile(label: "Left to delete", value: bytes(planned - freed),
                     detail: "\(ps.reduce(0) { $0 + $1.remainingCount }.formatted()) items")
            StatTile(label: "Checked", value: model.messages?.scannedAt?.formatted(.relative(presentation: .named)) ?? "—",
                     detail: model.messagesScan.isRunning ? "Checking…" : nil)
        }
    }
}

struct ChecklistCard: View {
    @Environment(AuditModel.self) private var model
    let item: CleanupItem
    let show: (CleanupItem) -> Void

    private var chat: ConversationRecord? { model.messages?.conversations.first { $0.rowID == item.chatRowID } }
    private var title: String { chat.map { model.title(for: $0) } ?? "Deleted conversation" }

    var body: some View {
        let p = item.progress(present: model.presentAttachmentGUIDs)
        let isDone = item.doneAt != nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: p.isComplete || isDone ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(p.isComplete || isDone ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text("\(Self.kindTitle(item.kind)) · \(item.attachments.count.formatted()) items · \(bytes(item.plannedBytes))")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(p.isComplete ? "All deleted" : "\(bytes(p.removedBytes)) of \(bytes(item.plannedBytes))")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            ProgressView(value: p.fraction).tint(p.isComplete ? .green : .accentColor)
            if !isDone {
                Text(steps).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Show Items") { show(item) }.disabled(p.remainingCount == 0)
                    Button("Open Messages") { openMessages() }
                    if item.kind == .largeVideos {
                        Button("Storage Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!) }
                    }
                    Spacer()
                    Menu {
                        Button(p.isComplete ? "Mark Done" : "Mark Done Anyway") { model.markDone(item.id) }
                        Button("Remove from Checklist", role: .destructive) { model.removeFromChecklist(item.id) }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).fixedSize()
                }
            } else {
                HStack {
                    Spacer()
                    Button("Move Back") { model.markDone(item.id, false) }
                    Button("Remove", role: .destructive) { model.removeFromChecklist(item.id) }
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .opacity(isDone ? 0.7 : 1)
    }

    private var steps: String {
        switch item.kind {
        case .largeVideos:
            "In Messages, open \(title) → Info → Photos, select the videos and delete them. Or use System Settings → General → Storage → Messages."
        default:
            "In Messages, open \(title) → Info → Photos, select the items and delete them."
        }
    }

    /// One-to-one chats open at the person; otherwise just Messages. Opening never changes anything.
    private func openMessages() {
        if let c = chat, !c.isGroup, let handle = c.participants.first,
           let url = URL(string: "sms:" + (handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle)) {
            NSWorkspace.shared.open(url)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    static func kindTitle(_ k: CleanupItem.Kind) -> String {
        switch k {
        case .inPhotos: "Already in Photos"
        case .largeVideos: "Videos over 10 MB"
        case .older: "Older than a year"
        }
    }
}

/// The items still to delete, by date (the order Messages' Info → Photos shows them).
struct ChecklistItemsSheet: View {
    @Environment(AuditModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: CleanupItem

    var body: some View {
        let remaining = (model.messages?.attachments ?? [])
            .filter { item.attachments[$0.guid] != nil }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        VStack(spacing: 0) {
            HStack {
                Text("\(ChecklistCard.kindTitle(item.kind)) · \(remaining.count.formatted()) left").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
            Divider()
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
                    ForEach(remaining, id: \.rowID) { a in
                        VStack(spacing: 4) {
                            AttachmentThumb(path: a.isOnDisk ? a.path : nil, kind: a.kind, size: 110)
                            Text(a.date?.formatted(date: .abbreviated, time: .omitted) ?? "—").font(.caption)
                            Text(bytes(a.bytes)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .padding(12)
            }
        }
        .frame(minWidth: 640, minHeight: 480)
    }
}
