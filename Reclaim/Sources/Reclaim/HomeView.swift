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
            let decks = ClutterCategory.allCases.map(TriageDeck.category)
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

    @Environment(\.homeEntrance) private var entrance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False until Home appears when arriving from the welcome screen, so its sections ease in.
    @State private var appeared = false

    var body: some View {
        let jobs = jobs
        let total = jobs.map(\.bytes).reduce(0, +)
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                ICloudSection()
                    .entrance(shown, step: 0, start: 0.3, reduceMotion: reduceMotion)

                Group {
                    if total > 0 {
                        HeroNumber(value: DS.size(total), label: "You can free up")
                            .animation(.smooth, value: total)
                    } else if isMeasuring {
                        HStack(spacing: DS.Space.m) {
                            ProgressView().controlSize(.small)
                            Text("Measuring…").font(.system(size: 19)).foregroundStyle(DS.Color.secondaryText)
                        }
                    }
                }
                .entrance(shown, step: 1, start: 0.3, reduceMotion: reduceMotion)

                PermissionRows()
                    .entrance(shown, step: 2, start: 0.3, reduceMotion: reduceMotion)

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
                    .entrance(shown, step: 3, start: 0.3, reduceMotion: reduceMotion)
                }

                FreedSoFar()
                    .entrance(shown, step: 4, start: 0.3, reduceMotion: reduceMotion)
            }
            .padding(.horizontal, DS.Space.page).padding(.vertical, 40)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Home")
        .onAppear { appeared = true }
    }

    /// Sections are in place, except for the first moments after arriving from the welcome screen.
    private var shown: Bool { !entrance || appeared }
}

/// How full iCloud is, all of it worked out by Reclaim (`ICloudUsage`): free space read from
/// Apple (`brctl quota`) at once; the plan, used space and the bar follow as soon as Photos and
/// Messages have been measured. Nothing is typed in.
private struct ICloudSection: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        let free = model.icloudFreeBytes
        let photos = model.photosBreakdown?.total.bytes
        let messages = model.messagesBreakdown?.total.bytes ?? 0
        let usage = free.flatMap { f in photos.flatMap { ICloudUsage.estimate(freeBytes: f, photosBytes: $0, messagesBytes: messages) } }
        if let usage {
            let segments = [
                StorageBar.Segment(label: "Photos", bytes: usage.photosBytes, color: DS.Color.photos),
                StorageBar.Segment(label: "Messages", bytes: usage.messagesBytes, color: DS.Color.messages),
                StorageBar.Segment(label: "Everything else", bytes: usage.otherBytes, color: DS.Color.other),
            ].filter { $0.bytes > 0 }
            VStack(alignment: .leading, spacing: DS.Space.m) {
                SectionHeader(title: "iCloud") {
                    Text("About \(DS.size(usage.usedBytes)) of \(DS.size(usage.planBytes)) used · \(DS.size(usage.freeBytes)) free")
                        .font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                }
                StorageBar(segments: segments, capacity: usage.planBytes)
            }
        } else if let free {
            GroupedRows { row { Text("\(DS.size(free)) free").font(DS.Font.rowTitle).monospacedDigit() } }
        } else {
            GroupedRows { row { Text("Checking iCloud…").font(DS.Font.rowTitle).foregroundStyle(DS.Color.secondaryText) } }
        }
    }

    private func row<Trailing: View>(@ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: DS.Space.l) {
            Image(systemName: "icloud").font(.system(size: 22)).foregroundStyle(Color.accentColor).frame(width: 30)
                .accessibilityHidden(true)
            Text("iCloud").font(DS.Font.rowTitle)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }
}

/// Asks for the permissions a job needs, only while one is missing.
private struct PermissionRows: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        let photos = model.photosAccess == .authorized || model.photosAccess == .limited
        let messages = model.messagesAccess.isGranted || model.messagesAccess == .noMessagesDatabase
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
                    row("message", "Allow Reclaim to read Messages", "Allow") {
                        Task { await model.allowMessages() }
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
