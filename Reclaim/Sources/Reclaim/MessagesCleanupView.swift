import AppKit
import Charts
import Observation
import SwiftUI
import ReclaimCore

/// Clean Up Messages: one screen. Reclaim says what's safe; the user deletes in System
/// Settings' own Messages list, which this list mirrors (same order, names and sizes).
/// Reclaim watches Messages and drops rows as they're deleted. It never deletes anything.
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

struct MessagesCleanupView: View {
    @Environment(AuditModel.self) private var model
    @Bindable var cleanup: MessagesCleanupModel
    @State private var showAll = true

    private var inPhotos: Set<Int64> { Set(model.photoMatches.keys) }
    private var attachments: [AttachmentRecord] { model.messages?.attachments ?? [] }

    var body: some View {
        Group {
            if model.messages == nil {
                ContentUnavailableView("Messages not read yet", systemImage: "message",
                                       description: Text("Reclaim needs Full Disk Access to read Messages."))
            } else if model.matchScan.isRunning && model.photoMatches.isEmpty {
                ProgressView("Comparing Messages with your Photos library…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
            }
        }
        .onAppear { cleanup.watch(model) }
        .onChange(of: model.messages?.scannedAt) { cleanup.watch(model) }
    }

    private var content: some View {
        let videos = MessagesCleanupList.safeTotals(attachments: attachments, inPhotos: inPhotos, gone: cleanup.gone, kind: .video)
        let photos = MessagesCleanupList.safeTotals(attachments: attachments, inPhotos: inPhotos, gone: cleanup.gone, kind: .image)
        let rows = MessagesCleanupList.rows(attachments: attachments, inPhotos: inPhotos, gone: cleanup.gone)
        let shown = showAll ? rows : rows.filter { $0.status == .safe }
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(bytes(videos.bytes))
                        .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText()).animation(.smooth, value: videos.bytes)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("of videos in Messages are already in your Photos library").font(.title3)
                        Text("\(videos.count.formatted()) videos · your texts stay").foregroundStyle(.secondary)
                    }
                    Spacer()
                    FreedBadge(gone: cleanup.gone)
                }
                HStack(alignment: .top, spacing: 12) {
                    StepCard(number: 1, title: "Open the Messages list", detail: "In System Settings, click ⓘ next to Messages.") {
                        Button("Open Storage Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    StepCard(number: 2, title: "Delete the rows marked Safe",
                             detail: "Same order as below. ⌘-click to select several, then Delete…. This deletes them from iCloud and all your devices, for good.") {
                        EmptyView()
                    }
                    ICloudTrackingCard()
                }
            }
            .padding(24)
            Divider()
            HStack {
                Text("Largest in Messages").font(.headline)
                Text("\(rows.filter { $0.status == .safe }.count) of \(rows.count) safe").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Picker("Show", selection: $showAll) {
                    Text("All").tag(true)
                    Text("Safe only").tag(false)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 180)
            }
            .padding(.horizontal, 24).padding(.vertical, 10)
            Table(shown) {
                TableColumn("") { r in StatusPill(status: r.status) }.width(64)
                TableColumn("Name") { r in
                    HStack(spacing: 8) {
                        AttachmentThumb(path: r.attachment.path, kind: r.attachment.kind, size: 22)
                        Text(r.name).lineLimit(1).foregroundStyle(r.status == .safe ? .primary : .secondary)
                    }
                }
                TableColumn("Size") { r in Text(r.size).monospacedDigit() }.width(80)
            }
            .frame(minHeight: 160, maxHeight: .infinity)
            .animation(.default, value: shown.map(\.id))
            if photos.count > 0 {
                Divider()
                PhotosHint(count: photos.count, bytes: photos.bytes)
                    .padding(.horizontal, 24).padding(.vertical, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

}

private struct StepCard<Accessory: View>: View {
    let number: Int
    let title: String
    let detail: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("\(number)").font(.callout.bold()).frame(width: 22, height: 22)
                    .background(Circle().fill(Color.accentColor.opacity(0.2)))
                Text(title).font(.headline)
            }
            Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            accessory
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct StatusPill: View {
    let status: MessagesCleanupList.Status

    var body: some View {
        let (text, color): (String, Color) = switch status {
        case .safe: ("Safe", .green)
        case .keep: ("Keep", .secondary)
        case .unsure: ("Keep", .orange)
        }
        Text(text)
            .font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
            .help(help)
    }

    private var help: String {
        switch status {
        case .safe: "Already in your Photos library"
        case .keep: "Only in Messages"
        case .unsure: "Another item has the same name and size, and only one is in Photos"
        }
    }
}

/// Step 3: Apple's figure over time — the only reliable measure of iCloud space freed.
private struct ICloudTrackingCard: View {
    @Environment(AuditModel.self) private var model
    @State private var entry: Double?

    var body: some View {
        let r = model.icloudReadings
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("3").font(.callout.bold()).frame(width: 22, height: 22)
                    .background(Circle().fill(Color.accentColor.opacity(0.2)))
                Text("Check iCloud").font(.headline)
                Spacer()
                if let drop = r.dropBytes {
                    Text(drop >= 0 ? "−\(bytes(drop))" : "+\(bytes(-drop))").font(.headline).monospacedDigit()
                        .foregroundStyle(drop > 0 ? .green : .secondary)
                }
            }
            if r.readings.count > 1 {
                Chart(r.readings) { p in
                    LineMark(x: .value("Date", p.date), y: .value("GB", p.gb))
                    PointMark(x: .value("Date", p.date), y: .value("GB", p.gb))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis(.hidden)
                .frame(height: 34)
            } else {
                Text("Every few days, enter Messages from System Settings → Apple Account → iCloud.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                TextField("GB", value: $entry, format: .number)
                    .textFieldStyle(.roundedBorder).frame(width: 70)
                    .onSubmit(add)
                Text("GB").foregroundStyle(.secondary)
                Button("Add", action: add).disabled(entry == nil)
                Spacer()
                if let last = r.latest {
                    Text("\(last.gb.formatted()) GB · \(last.date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 112, maxHeight: 112, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .help("iCloud can take days to weeks to show deletions.")
    }

    private func add() {
        guard let gb = entry, gb > 0 else { return }
        model.addICloudReading(gb)
        entry = nil
    }
}

/// Bytes deleted from Messages since the starting point, live (this Mac's view).
private struct FreedBadge: View {
    @Environment(AuditModel.self) private var model
    let gone: Set<String>

    var body: some View {
        let goneBytes = (model.messages?.attachments ?? []).filter { gone.contains($0.guid) }.reduce(Int64(0)) { $0 + $1.bytes }
        let now = (model.messagesBreakdown?.total.bytes ?? 0) - goneBytes
        let freed = max(0, (model.savingsBaseline?.measuredBytes ?? now) - now)
        VStack(alignment: .trailing, spacing: 2) {
            Text(bytes(freed)).font(.title2.bold()).monospacedDigit()
                .contentTransition(.numericText()).animation(.smooth, value: freed)
            Text("deleted since \(model.savingsBaseline?.takenAt.formatted(date: .abbreviated, time: .omitted) ?? "today")")
                .font(.caption).foregroundStyle(.secondary)
        }
        .contextMenu { Button("Start Counting From Now") { model.setBaselineNow() } }
    }
}

/// Photos are many small items, spread over conversations: a second, optional pass.
private struct PhotosHint: View {
    @Environment(AuditModel.self) private var model
    let count: Int
    let bytes: Int64
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            let top = topConversations()
            VStack(alignment: .leading, spacing: 6) {
                Text("In Messages, open a conversation's details, then Photos. Select the ones you have in Photos and delete them.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(top, id: \.0.rowID) { chat, b, n in
                    HStack {
                        Text(model.title(for: chat)).lineLimit(1)
                        Spacer()
                        Text("\(n.formatted()) · \(ReclaimCoreBytes(b))").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.top, 6)
        } label: {
            Text("Also \(ReclaimCoreBytes(bytes)) in \(count.formatted()) photos that are already in Photos")
        }
    }

    private func topConversations() -> [(ConversationRecord, Int64, Int)] {
        var by: [Int64: (Int64, Int)] = [:]
        for a in model.messages?.attachments ?? [] where a.kind == .image && model.photoMatches[a.rowID] != nil {
            if let c = a.chatRowID { by[c, default: (0, 0)].0 += a.bytes; by[c, default: (0, 0)].1 += 1 }
        }
        let chats = Dictionary(uniqueKeysWithValues: (model.messages?.conversations ?? []).map { ($0.rowID, $0) })
        return by.compactMap { k, v in chats[k].map { ($0, v.0, v.1) } }.sorted { $0.1 > $1.1 }.prefix(8).map { $0 }
    }
}

private func ReclaimCoreBytes(_ b: Int64) -> String { bytes(b) }
