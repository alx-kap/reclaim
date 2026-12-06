import AppKit
import SwiftUI
import ReclaimCore

/// Home: how full iCloud is, how much can be freed, and the jobs that free it
/// (docs/UI-OVERHAUL.md §3). Only jobs that exist in the app are listed.
struct HomeView: View {
    @Environment(AuditModel.self) private var model
    @Environment(AppNavigation.self) private var nav
    @Environment(VideosModel.self) private var videos
    @Environment(MessagesCleanupModel.self) private var cleanup
    @Environment(SimilarModel.self) private var similar
    @Environment(ClutterModel.self) private var clutter

    private struct Job: Identifiable {
        let id: SidebarItem
        let symbol: String
        let tint: Color
        let title: String
        let detail: String
        let bytes: Int64
    }

    private var jobs: [Job] {
        var list: [Job] = []
        if let lever = model.levers.first(where: { $0.id == .reencodeVideos }), lever.estimatedBytes > 0 {
            list.append(Job(id: .videos, symbol: "video", tint: DS.Color.photos, title: "Make videos smaller",
                            detail: "\(lever.candidateCount.formatted()) videos · every video stays", bytes: lever.estimatedBytes))
        }
        if let attachments = model.messages?.attachments {
            let t = MessagesCleanupList.safeTotals(attachments: attachments, inPhotos: Set(model.photoMatches.keys),
                                                   gone: cleanup.gone, kind: .video)
            if t.bytes > 0 {
                list.append(Job(id: .cleanup, symbol: "message", tint: DS.Color.messages,
                                title: "Remove Messages videos you already have in Photos",
                                detail: "\(t.count.formatted()) videos · your texts stay", bytes: t.bytes))
            }
        }
        if similar.state == .ready, similar.possibleBytes > 0 {
            list.append(Job(id: .similar, symbol: "square.on.square", tint: DS.Color.livePhotos,
                            title: "Remove extra shots of the same moment",
                            detail: "\(similar.toReviewCount.formatted()) groups · you choose what stays", bytes: similar.possibleBytes))
        }
        if clutter.state == .ready {
            // Large videos are left out: shrinking them is the bigger, safer lever.
            let decks: [TriageDeck] = [.category(.screenshots), .category(.screenRecordings), .category(.documents), .category(.blurry)]
            let bytes = decks.reduce(Int64(0)) { $0 + clutter.bytes($1) }
            let count = decks.reduce(0) { $0 + clutter.ids($1).count }
            if bytes > 0 {
                list.append(Job(id: .clutter, symbol: "tray.full", tint: DS.Color.other,
                                title: "Go through screenshots, documents and blurry shots",
                                detail: "\(count.formatted()) items · you decide each one", bytes: bytes))
            }
        }
        return list.sorted { $0.bytes > $1.bytes }
    }

    private var isMeasuring: Bool {
        model.photosScan.isRunning || model.messagesScan.isRunning || model.matchScan.isRunning
    }

    var body: some View {
        let jobs = jobs
        let total = jobs.map(\.bytes).reduce(0, +)
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                ICloudSection()

                if total > 0 {
                    HeroNumber(value: DS.size(total), label: "You can free up")
                        .animation(.smooth, value: total)
                } else if isMeasuring {
                    HStack(spacing: DS.Space.m) {
                        ProgressView().controlSize(.small)
                        Text("Measuring…").font(.system(size: 19)).foregroundStyle(DS.Color.secondaryText)
                    }
                }

                PermissionRows()

                if !jobs.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        SectionHeader("Free Up Space")
                        GroupedRows {
                            ForEach(Array(jobs.enumerated()), id: \.element.id) { i, job in
                                if i > 0 { GroupDivider(inset: 84) }
                                JobRow(symbol: job.symbol, tint: job.tint, title: job.title, detail: job.detail,
                                       amount: DS.size(job.bytes), isRecommended: i == 0) { nav.section = job.id }
                            }
                        }
                    }
                }

                FreedSoFar()
            }
            .padding(.horizontal, DS.Space.page).padding(.vertical, 40)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// How full iCloud is: free space read from Apple (`brctl quota`) at once, and the bar from the
/// figures typed in. Without a plan picked, used + free gives the size of the plan.
private struct ICloudSection: View {
    @Environment(AuditModel.self) private var model
    @Environment(AppNavigation.self) private var nav

    var body: some View {
        let f = model.appleFigures
        let free = model.icloudFreeBytes
        // A Messages reading typed in Clean Up Messages counts too.
        let messagesGB = f.messagesGB ?? model.icloudReadings.latest?.gb
        let parts: [(String, Double?, Color)] = [("Photos", f.photosGB, DS.Color.photos), ("Messages", messagesGB, DS.Color.messages),
                                                 ("Backups", f.backupsGB, DS.Color.livePhotos), ("Everything else", f.otherGB, DS.Color.other)]
        let segments = parts.compactMap { name, gb, color in gb.map { StorageBar.Segment(label: name, bytes: bytesFromGB($0), color: color) } }
        // A bar with only some parts would look full; ask for the numbers until Photos is in.
        if segments.isEmpty || f.photosGB == nil {
            GroupedRows {
                HStack(spacing: DS.Space.l) {
                    Image(systemName: "icloud").font(.system(size: 22)).foregroundStyle(Color.accentColor).frame(width: 30)
                        .accessibilityHidden(true)
                    if let free {
                        Text("iCloud").font(DS.Font.rowTitle)
                        Spacer()
                        Text("\(DS.size(free)) free").font(DS.Font.rowTitle).monospacedDigit()
                        Button("Add Details…") { nav.showsICloudSheet = true }.secondaryAction()
                    } else {
                        Text("Add your iCloud numbers").font(DS.Font.rowTitle)
                        Spacer()
                        Button("Add…") { nav.showsICloudSheet = true }.secondaryAction()
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 14)
            }
        } else {
            let used = segments.map(\.bytes).reduce(0, +)
            let capacity = f.planGB.map(bytesFromGB) ?? free.map { used + $0 }
            VStack(alignment: .leading, spacing: DS.Space.m) {
                SectionHeader(title: "iCloud") {
                    HStack(spacing: DS.Space.s) {
                        Text(summary(used: used, capacity: capacity, free: free))
                            .foregroundStyle(DS.Color.secondaryText)
                        Button("Update…") { nav.showsICloudSheet = true }.buttonStyle(.link)
                    }
                    .font(DS.Font.body)
                }
                StorageBar(segments: segments, capacity: capacity)
            }
        }
    }

    private func summary(used: Int64, capacity: Int64?, free: Int64?) -> String {
        var s = capacity.map { "\(DS.size(used)) of \(DS.size($0)) used" } ?? "\(DS.size(used)) used"
        if let free { s += " · \(DS.size(free)) free" }
        return s
    }
}

/// Asks for the permissions a job needs, only while one is missing.
private struct PermissionRows: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        let photos = model.photosAccess == .authorized || model.photosAccess == .limited
        let messages = model.fullDiskAccess == .granted || model.fullDiskAccess == .noMessagesDatabase
        if !photos || !messages {
            GroupedRows {
                if !photos {
                    row("photo.on.rectangle", "Allow Reclaim to see your Photos library",
                        model.photosAccess == .notDetermined ? "Allow" : "Open Settings") {
                        if model.photosAccess == .notDetermined { Task { await model.requestPhotos() } }
                        else { NSWorkspace.shared.open(PhotoLibraryAccess.settingsURL) }
                    }
                }
                if !photos && !messages { GroupDivider(inset: 66) }
                if !messages {
                    row("message", "Allow Reclaim to read Messages", "Open Settings") {
                        NSWorkspace.shared.open(FullDiskAccess.settingsURL)
                    }
                }
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: DS.Space.l) {
            Image(systemName: symbol).font(.system(size: 20)).foregroundStyle(Color.accentColor).frame(width: 30)
                .accessibilityHidden(true)
            Text(title).font(DS.Font.rowTitle)
            Spacer()
            Button(button, action: action).primaryAction()
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }
}

/// "20.1 GB freed so far": shrunk videos, removed extra shots, and what was deleted from Messages.
private struct FreedSoFar: View {
    @Environment(AuditModel.self) private var model
    @Environment(AppNavigation.self) private var nav
    @Environment(VideosModel.self) private var videos
    @Environment(MessagesCleanupModel.self) private var cleanup
    @Environment(SimilarModel.self) private var similar
    @Environment(ClutterModel.self) private var clutter

    var body: some View {
        let freed = videos.totalSaved + similar.totalFreed + clutter.totalFreed + model.messagesDeletedBytes(gone: cleanup.gone)
        if freed > 0 {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(DS.Color.freed)
                    .accessibilityHidden(true)
                Text("\(Text(DS.size(freed)).bold().foregroundStyle(DS.Color.freed)) freed so far")
                Button("History") { nav.section = .history }.buttonStyle(.link)
            }
            .font(DS.Font.body)
            .foregroundStyle(DS.Color.secondaryText)
        }
    }
}

/// Apple's figures are decimal GB.
func bytesFromGB(_ gb: Double) -> Int64 { Int64((gb * 1_000_000_000).rounded()) }
