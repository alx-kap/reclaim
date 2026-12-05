import AppKit
import Charts
import QuickLookThumbnailing
import SwiftUI
import ReclaimCore

struct MessagesView: View {
    @Environment(AuditModel.self) private var model
    @State private var selectedChat: ConversationRecord.ID?
    @State private var showsInspector = false
    @State private var showsBreakdown = false

    var body: some View {
        Group {
            if model.fullDiskAccess != .granted && model.messages == nil {
                PermissionNeeded(title: "Full Disk Access needed",
                                 message: "To read a copy of your Messages database, turn on Reclaim in System Settings → Privacy & Security → Full Disk Access. Reclaim never changes Messages.",
                                 button: "Open Settings") {
                    NSWorkspace.shared.open(FullDiskAccess.settingsURL)
                }
            } else if let b = model.messagesBreakdown {
                content(b)
            } else {
                ProgressView("Reading Messages…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .inspector(isPresented: $showsInspector) {
            Group {
                if let id = selectedChat, let chat = model.messagesBreakdown?.conversations.first(where: { $0.id == id }) {
                    ConversationDetail(chat: chat)
                } else {
                    ContentUnavailableView("No Conversation Selected", systemImage: "bubble.left.and.bubble.right")
                }
            }
            .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
        }
        .toolbar {
            ToolbarItem {
                Button { showsInspector.toggle() } label: { Label("Details", systemImage: "info.circle") }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show details")
            }
        }
        .onChange(of: selectedChat) { if selectedChat != nil { showsInspector = true } }
    }

    private func content(_ b: MessagesBreakdown) -> some View {
        let video = b.byKind[.video]?.bytes ?? 0, image = b.byKind[.image]?.bytes ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                StorageHeader(title: "Messages", value: DS.size(b.total.bytes), label: headerLabel(b))
                StorageBar(segments: [
                    .init(label: "Videos", bytes: video, color: DS.Color.photos),
                    .init(label: "Photos", bytes: image, color: DS.Color.messages),
                    .init(label: "Other", bytes: max(0, b.total.bytes - video - image), color: DS.Color.other),
                ].filter { $0.bytes > 0 })
                DisclosureGroup(isExpanded: $showsBreakdown.animation()) {
                    VStack(alignment: .leading, spacing: DS.Space.xl) {
                        HStack(alignment: .top, spacing: 40) {
                            TypeTable(rows: b.byKind.sorted { $0.value.bytes > $1.value.bytes }
                                .map { .init(name: kindName($0.key), count: $0.value.count, bytes: $0.value.bytes) })
                                .frame(minWidth: 280)
                            YearChart(years: b.byYear.filter { $0.key != 0 }.sorted { $0.key < $1.key }.map { ($0.key, $0.value.bytes) },
                                      color: DS.Color.messages, height: 180)
                                .frame(minWidth: 320)
                        }
                        KeepMessagesCard()
                    }
                    .padding(.top, DS.Space.m)
                } label: {
                    Text("Breakdown").font(DS.Font.headline)
                }
            }
            .padding(.horizontal, DS.Space.page).padding(.top, DS.Space.xxl).padding(.bottom, DS.Space.l)
            ConversationTable(conversations: b.conversations, selection: $selectedChat)
        }
    }

    private func headerLabel(_ b: MessagesBreakdown) -> String {
        var parts = ["in \(b.conversations.count.formatted()) conversations"]
        if case .running = model.matchScan, model.photoMatches.isEmpty {
            parts.append("checking Photos…")
        } else if model.inPhotosTotal.bytes > 0 {
            parts.append("\(DS.size(model.inPhotosTotal.bytes)) also in Photos")
        }
        return parts.joined(separator: " · ")
    }
}

func kindName(_ k: AttachmentRecord.Kind) -> String { k.displayName }

/// What Messages' own "Keep messages" setting would remove. Information only.
struct KeepMessagesCard: View {
    @Environment(AuditModel.self) private var model
    @State private var period: KeepMessages.Period = .oneYear
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            details.padding(.top, 10)
        } label: {
            Text("Keep Messages").font(DS.Font.headline)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation { expanded.toggle() } }
        }
    }

    private var details: some View {
        let e = KeepMessages.estimate(period, attachments: model.messages?.attachments ?? [],
                                      messageDayCounts: model.messages?.messageDayCounts ?? [:],
                                      inPhotos: Set(model.photoMatches.keys))
        let hasDays = !(model.messages?.messageDayCounts.isEmpty ?? true)
        return VStack(alignment: .leading, spacing: 10) {
            Picker("Keep messages for", selection: $period) {
                ForEach(KeepMessages.Period.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 260)
            Grid(alignment: .leading, horizontalSpacing: DS.Space.l, verticalSpacing: 6) {
                GridRow { Text("Would remove"); Text("\(DS.size(e.bytes)) · \(e.attachments.formatted()) attachments") }
                GridRow { Text("Texts"); Text(hasDays ? e.messages.formatted() : "—") }
                GridRow { Text("Already in Photos"); Text(DS.size(e.bytesInPhotos)) }
            }
            .font(DS.Font.body).monospacedDigit()
            Label("Set in Messages → Settings → General → Keep messages. It deletes texts too, on all your devices, and can't be undone.",
                  systemImage: "exclamationmark.triangle")
                .font(DS.Font.body).foregroundStyle(DS.Color.destructive)
        }
    }
}

/// One way to free space in a conversation.
struct SuggestionRow: View {
    @Environment(AuditModel.self) private var model
    let suggestion: ConversationTriage.Suggestion
    let chat: ConversationRecord

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 18)
            Text(title)
            Spacer()
            Text("\(suggestion.count.formatted()) · \(DS.size(suggestion.bytes))")
                .monospacedDigit().foregroundStyle(.secondary)
        }
        .help(help)
    }

    private var title: String {
        switch suggestion.kind {
        case .inPhotos: "Already in Photos"
        case .largeVideos: "Videos over 10 MB"
        case .older: "Older than a year"
        }
    }

    private var icon: String {
        switch suggestion.kind {
        case .inPhotos: "photo.on.rectangle"
        case .largeVideos: "video"
        case .older: "clock"
        }
    }

    private var tint: Color { suggestion.kind == .inPhotos ? .green : .secondary }

    private var help: String {
        switch suggestion.kind {
        case .inPhotos: "These are already in your Photos library."
        case .largeVideos: "Not in Photos. Save any you want to keep first."
        case .older: "Includes items listed above."
        }
    }
}

/// Marks an attachment found in the Photos library.
struct InPhotosBadge: View {
    let match: PhotosMatcher.Match

    var body: some View {
        Label("In Photos", systemImage: "photo.on.rectangle")
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(.green.opacity(0.18), in: Capsule())
            .foregroundStyle(.green)
            .help(match.method == .identicalFile ? "Identical file in Photos"
                  : match.method == .sameVideoMetadata ? "Same video in Photos (date and length)" : "Same picture in Photos")
    }
}

struct ConversationTable: View {
    @Environment(AuditModel.self) private var model
    let conversations: [ConversationRecord]
    @Binding var selection: ConversationRecord.ID?
    @State private var sortOrder = [KeyPathComparator(\Row.canFree, order: .reverse)]

    struct Row: Identifiable {
        let chat: ConversationRecord
        let canFree: Int64
        let inPhotos: Int64
        let title: String
        var id: Int64 { chat.rowID }
        var size: Int64 { chat.totals.bytes }
        var items: Int { chat.totals.count }
        var last: Date { chat.totals.lastDate ?? .distantPast }
        var onMac: Double { Double(chat.totals.bytesOnDisk) / Double(max(chat.totals.bytes, 1)) }
    }

    private var rows: [Row] {
        conversations.map { c in
            Row(chat: c, canFree: model.triage[c.rowID]?.canFree ?? 0,
                inPhotos: model.inPhotosByChat[c.rowID]?.bytes ?? 0, title: model.title(for: c))
        }
        .sorted(using: sortOrder)
    }

    var body: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Conversation", value: \Row.title) { r in
                HStack(spacing: 8) {
                    Avatar(title: r.title, isGroup: r.chat.isGroup)
                    Text(r.title).lineLimit(1)
                }
                .padding(.vertical, 3)
            }
            .width(min: 160, ideal: 240)
            TableColumn("Size", value: \Row.size) { r in Text(DS.size(r.size)).monospacedDigit() }.width(90)
            TableColumn("Can Free", value: \Row.canFree) { r in
                Text(r.canFree > 0 ? DS.size(r.canFree) : "—").monospacedDigit()
                    .foregroundStyle(r.canFree > 0 ? .primary : .tertiary)
            }
            .width(90)
            TableColumn("Also in Photos", value: \Row.inPhotos) { r in
                Text(r.inPhotos > 0 ? DS.size(r.inPhotos) : "—").monospacedDigit()
                    .foregroundStyle(r.inPhotos > 0 ? .primary : .tertiary)
            }
            .width(110)
            TableColumn("Items", value: \Row.items) { r in Text(r.items.formatted()).monospacedDigit() }.width(70)
            TableColumn("Years", value: \Row.last) { r in Text(span(r.chat.totals)).foregroundStyle(DS.Color.secondaryText) }.width(min: 80, ideal: 95)
        }
        .font(DS.Font.body)
    }

    private func span(_ t: ConversationRecord.Totals) -> String {
        guard let a = t.firstDate, let b = t.lastDate else { return "—" }
        let y1 = Calendar.current.component(.year, from: a), y2 = Calendar.current.component(.year, from: b)
        return y1 == y2 ? "\(y1)" : "\(y1)–\(y2)"
    }
}

struct Avatar: View {
    let title: String
    let isGroup: Bool

    var body: some View {
        ZStack {
            Circle().fill(Color.secondary.opacity(0.25))
            if isGroup { Image(systemName: "person.2.fill").font(.system(size: 11)) }
            else { Text(initials).font(.system(size: 11, weight: .semibold)) }
        }
        .frame(width: 28, height: 28)
    }

    private var initials: String {
        let words = title.split(separator: " ").filter { $0.first?.isLetter == true }
        if words.isEmpty { return "#" }
        return words.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

/// A conversation's largest attachments.
struct ConversationDetail: View {
    @Environment(AuditModel.self) private var model
    let chat: ConversationRecord
    @State private var list: ListKind = .largest
    @State private var comparing: (AttachmentRecord, PhotosMatcher.Match)?
    @State private var saving = false

    enum ListKind: Hashable { case largest, inPhotos }

    var body: some View {
        let all = (model.messages?.attachments ?? []).filter { $0.chatRowID == chat.rowID }
        let shown = (list == .inPhotos ? all.filter { model.photoMatches[$0.rowID] != nil } : all)
            .sorted { $0.bytes > $1.bytes }
            .prefix(list == .inPhotos ? 500 : 50)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(model.title(for: chat)).font(.system(size: 20, weight: .bold))
                Text("\(DS.size(chat.totals.bytes)) in \(chat.totals.count.formatted()) attachments")
                    .foregroundStyle(DS.Color.secondaryText)
                ForEach(kindsSorted, id: \.0) { kind, b in
                    LabeledContent(kindName(kind), value: DS.size(b))
                }
                if chat.totals.bytesFromMe > 0 { LabeledContent("Sent by you", value: DS.size(chat.totals.bytesFromMe)) }
                LabeledContent("On this Mac", value: "\(Int((Double(chat.totals.bytesOnDisk) / Double(max(chat.totals.bytes, 1)) * 100).rounded()))%")
                if let t = model.triage[chat.rowID], !t.suggestions.isEmpty {
                    Text("Suggestions").font(DS.Font.headline).padding(.top, 6)
                    ForEach(t.suggestions, id: \.kind) { SuggestionRow(suggestion: $0, chat: chat) }
                }
                Button("Save Attachments…", systemImage: "square.and.arrow.down") { saving = true }
                    .padding(.top, 4)
                    .help("To delete, open this conversation in Messages → Info → Photos or Files.")
                Picker("Show", selection: $list) {
                    Text("Largest").tag(ListKind.largest)
                    Text("In Photos").tag(ListKind.inPhotos)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.top, 6)
                .disabled(model.inPhotosByChat[chat.rowID] == nil)
                ForEach(Array(shown), id: \.rowID) { a in
                    let match = model.photoMatches[a.rowID]
                    Button {
                        if let match { comparing = (a, match) }
                    } label: {
                        HStack(spacing: 10) {
                            AttachmentThumb(path: a.isOnDisk ? a.path : nil, kind: a.kind)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(DS.size(a.bytes)).monospacedDigit().bold()
                                    if let match { InPhotosBadge(match: match) }
                                }
                                Text([a.date?.formatted(date: .abbreviated, time: .omitted),
                                      chat.isGroup ? model.senderName(a.senderHandle) : (a.isFromMe ? "Sent by you" : nil),
                                      a.isOnDisk ? nil : "not on this Mac"].compactMap { $0 }.joined(separator: " · "))
                                    .font(DS.Font.label).foregroundStyle(DS.Color.secondaryText)
                            }
                            Spacer()
                            if match != nil { Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(DS.Font.body)
            .padding()
        }
        .onChange(of: chat.rowID) { list = .largest }
        .sheet(isPresented: $saving) { SaveAttachmentsSheet(chat: chat) }
        .sheet(isPresented: Binding(get: { comparing != nil }, set: { if !$0 { comparing = nil } })) {
            if let (a, m) = comparing { MatchCompareSheet(attachment: a, match: m) }
        }
    }

    private var kindsSorted: [(AttachmentRecord.Kind, Int64)] {
        chat.totals.bytesByKind.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }
}

struct AttachmentThumb: View {
    let path: String?
    let kind: AttachmentRecord.Kind
    var size: CGFloat = 48
    /// Wider than tall for video rows; square when nil.
    var width: CGFloat?
    var cornerRadius: CGFloat = 4
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius).fill(.quaternary)
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
            else { Image(systemName: kind == .video ? "video" : "doc").foregroundStyle(.secondary) }
        }
        .frame(width: width ?? size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .task(id: path) {
            guard let path else { return }
            let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: (width ?? size) * 2, height: size * 2),
                                                       scale: 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
        }
    }
}
