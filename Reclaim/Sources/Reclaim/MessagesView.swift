import AppKit
import Charts
import QuickLookThumbnailing
import SwiftUI
import ReclaimCore

struct MessagesView: View {
    @Environment(AuditModel.self) private var model
    @State private var selectedChat: ConversationRecord.ID?

    var body: some View {
        DetailColumn(isPresented: selectedChat != nil, close: { selectedChat = nil }) {
            if model.fullDiskAccess != .granted && model.messages == nil {
                PermissionNeeded(title: "Full Disk Access needed",
                                 message: "To read a copy of your Messages database, turn on Reclaim in System Settings → Privacy & Security → Full Disk Access. Reclaim never changes Messages.",
                                 button: "Open Settings") {
                    NSWorkspace.shared.open(FullDiskAccess.settingsURL)
                }
                .toolbar { Button("Check again") { model.rescanMessages() } }
            } else if let b = model.messagesBreakdown {
                content(b)
            } else {
                ProgressView("Reading Messages…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } detail: {
            if let id = selectedChat, let chat = model.messagesBreakdown?.conversations.first(where: { $0.id == id }) {
                ConversationDetail(chat: chat)
            }
        }
    }

    private func content(_ b: MessagesBreakdown) -> some View {
        VSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Messages").font(.largeTitle.bold())
                    HStack(spacing: 12) {
                        StatTile(label: "Attachments", value: bytes(b.total.bytes), detail: "\(b.total.count.formatted()) items")
                        StatTile(label: "Videos", value: bytes(b.byKind[.video]?.bytes ?? 0),
                                 detail: "\((b.byKind[.video]?.count ?? 0).formatted()) items")
                        StatTile(label: "On this Mac", value: "\(Int((Double(b.onThisMac.bytes) / Double(max(b.total.bytes, 1)) * 100).rounded()))%",
                                 detail: "\(bytes(b.total.bytes - b.onThisMac.bytes)) not downloaded here")
                        InPhotosTile()
                        StatTile(label: "Conversations", value: b.conversations.count.formatted(), detail: "with attachments")
                    }
                    HStack(alignment: .top, spacing: 16) {
                        Card(title: "By type") {
                            let rows = b.byKind.sorted { $0.value.bytes > $1.value.bytes }
                            let top = rows.first?.value.bytes ?? 1
                            VStack(spacing: 10) {
                                ForEach(rows, id: \.key) { kind, t in
                                    SizeBarRow(label: kindName(kind), value: t.bytes, count: t.count, fraction: Double(t.bytes) / Double(top))
                                }
                            }
                        }
                        Card(title: "By year") {
                            Chart(b.byYear.filter { $0.key != 0 }.sorted { $0.key < $1.key }, id: \.key) { year, t in
                                BarMark(x: .value("Year", String(year)), y: .value("GB", gb(t.bytes)))
                                    .foregroundStyle(Color.accentColor.gradient)
                            }
                            .chartYAxisLabel("GB")
                            .frame(height: 180)
                        }
                    }
                }
                .padding(24)
            }
            .frame(minHeight: 200, idealHeight: 420)
            ConversationTable(conversations: b.conversations, selection: $selectedChat)
                .frame(minHeight: 200, idealHeight: 360)
        }
    }
}

func kindName(_ k: AttachmentRecord.Kind) -> String { k.displayName }

/// How much of Messages is already in the Photos library.
struct InPhotosTile: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        switch model.matchScan {
        case .running(_, let fraction) where model.photoMatches.isEmpty:
            StatTile(label: "Already in Photos", value: "…",
                     detail: fraction.map { "Checking \(Int(($0 * 100).rounded()))%" } ?? "Checking")
        case .failed(let e):
            StatTile(label: "Already in Photos", value: "—", detail: "Couldn't check").help(e)
        default:
            StatTile(label: "Already in Photos", value: bytes(model.inPhotosTotal.bytes),
                     detail: "\(model.inPhotosTotal.count.formatted()) items")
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

    var body: some View {
        Table(conversations, selection: $selection) {
            TableColumn("Conversation") { c in
                HStack(spacing: 8) {
                    Avatar(title: model.title(for: c), isGroup: c.isGroup)
                    Text(model.title(for: c)).lineLimit(1)
                }
            }
            .width(min: 160, ideal: 240)
            TableColumn("Size") { c in Text(bytes(c.totals.bytes)).monospacedDigit() }.width(80)
            TableColumn("Items") { c in Text(c.totals.count.formatted()).monospacedDigit() }.width(60)
            TableColumn("In Photos") { c in
                let b = model.inPhotosByChat[c.rowID]?.bytes ?? 0
                Text(b > 0 ? bytes(b) : "—").monospacedDigit().foregroundStyle(b > 0 ? .primary : .tertiary)
            }
            .width(75)
            TableColumn("Videos · Photos · Other") { c in SplitBar(totals: c.totals) }.width(min: 80, ideal: 120)
            TableColumn("Dates") { c in Text(span(c.totals)).foregroundStyle(.secondary) }.width(min: 70, ideal: 85)
            TableColumn("On Mac") { c in
                Text("\(Int((Double(c.totals.bytesOnDisk) / Double(max(c.totals.bytes, 1)) * 100).rounded()))%").monospacedDigit()
            }
            .width(55)
        }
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
            if isGroup { Image(systemName: "person.2.fill").font(.system(size: 9)) }
            else { Text(initials).font(.system(size: 9, weight: .semibold)) }
        }
        .frame(width: 22, height: 22)
    }

    private var initials: String {
        let words = title.split(separator: " ").filter { $0.first?.isLetter == true }
        if words.isEmpty { return "#" }
        return words.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }
}

/// Video / photo / other split of a conversation's bytes.
struct SplitBar: View {
    let totals: ConversationRecord.Totals

    var body: some View {
        let v = Double(totals.bytesByKind[.video] ?? 0)
        let p = Double(totals.bytesByKind[.image] ?? 0)
        let all = max(Double(totals.bytes), 1)
        GeometryReader { geo in
            HStack(spacing: 0) {
                Rectangle().fill(.purple).frame(width: geo.size.width * v / all)
                Rectangle().fill(.blue).frame(width: geo.size.width * p / all)
                Rectangle().fill(.gray.opacity(0.5))
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
        }
        .frame(height: 8)
        .help("Videos \(bytes(Int64(v))) · Photos \(bytes(Int64(p)))")
    }
}

/// A conversation's largest attachments.
struct ConversationDetail: View {
    @Environment(AuditModel.self) private var model
    let chat: ConversationRecord
    @State private var list: ListKind = .largest
    @State private var comparing: (AttachmentRecord, PhotosMatcher.Match)?

    enum ListKind: Hashable { case largest, inPhotos }

    var body: some View {
        let all = (model.messages?.attachments ?? []).filter { $0.chatRowID == chat.rowID }
        let shown = (list == .inPhotos ? all.filter { model.photoMatches[$0.rowID] != nil } : all)
            .sorted { $0.bytes > $1.bytes }
            .prefix(list == .inPhotos ? 500 : 50)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(model.title(for: chat)).font(.title2.bold())
                Text("\(bytes(chat.totals.bytes)) in \(chat.totals.count.formatted()) attachments")
                    .foregroundStyle(.secondary)
                ForEach(kindsSorted, id: \.0) { kind, b in
                    LabeledContent(kindName(kind), value: bytes(b))
                }
                if chat.totals.bytesFromMe > 0 { LabeledContent("Sent by you", value: bytes(chat.totals.bytesFromMe)) }
                if let p = model.inPhotosByChat[chat.rowID] {
                    LabeledContent("Already in Photos", value: "\(bytes(p.bytes)) · \(p.count.formatted()) items")
                }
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
                                    Text(bytes(a.bytes)).monospacedDigit().bold()
                                    if let match { InPhotosBadge(match: match) }
                                }
                                Text([a.date?.formatted(date: .abbreviated, time: .omitted),
                                      chat.isGroup ? model.senderName(a.senderHandle) : (a.isFromMe ? "Sent by you" : nil),
                                      a.isOnDisk ? nil : "not on this Mac"].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if match != nil { Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text("To delete, open this conversation in Messages → Info → Photos or Files.")
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 6)
            }
            .padding()
        }
        .onChange(of: chat.rowID) { list = .largest }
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
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(.quaternary)
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
            else { Image(systemName: kind == .video ? "video" : "doc").foregroundStyle(.secondary) }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: path) {
            guard let path else { return }
            let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: CGSize(width: 96, height: 96),
                                                       scale: 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
        }
    }
}
