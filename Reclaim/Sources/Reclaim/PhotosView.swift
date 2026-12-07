import AppKit
import AVKit
import Charts
import SwiftUI
import ReclaimCore

struct PhotosView: View {
    @Environment(AuditModel.self) private var model
    @Environment(AppNavigation.self) private var nav
    @Environment(VideosModel.self) private var videos
    @Environment(ClutterModel.self) private var clutter
    @State private var focus: String?
    @State private var showsInspector = false
    @State private var preview: Item?
    @State private var confirmDelete: AssetRecord?
    @State private var deleting = false
    @State private var deleteError: String?
    /// Items already deleted here, hidden until the next scan drops them.
    @State private var deleted: Set<String> = []
    /// Whether the guard lets Reclaim change the item in the panel (dev builds: test copies only).
    @State private var focusAllowed = TestSetGuard.isLifted

    private struct Item: Identifiable {
        let asset: AssetRecord
        var id: String { asset.localIdentifier }
    }

    var body: some View {
        Group {
            if model.photosAccess != .authorized && model.photosAccess != .limited {
                PermissionNeeded(title: "Photos access needed",
                                 message: "Reclaim needs to read your photo library to measure it. It never changes anything.",
                                 button: model.photosAccess == .notDetermined ? "Allow…" : "Open Settings") {
                    if model.photosAccess == .notDetermined {
                        Task { await model.requestPhotos(); model.rescanPhotos() }
                    } else {
                        NSWorkspace.shared.open(PhotoLibraryAccess.settingsURL)
                    }
                }
            } else if let b = model.photosBreakdown {
                content(b)
            } else {
                LoadingState(text: "Reading your library…")
            }
        }
        .sidePanel(isPresented: $showsInspector, width: 300) {
            Group {
                if let a = model.photosBreakdown?.largest.first(where: { $0.localIdentifier == focus }), !deleted.contains(a.localIdentifier) {
                    AssetDetail(asset: a, onPreview: { preview = Item(asset: a) }) {
                        actions(a)
                    }
                } else {
                    ContentUnavailableView("No Item Selected", systemImage: "photo")
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showsInspector.toggle() } label: { Label("Details", systemImage: "info.circle") }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show details")
            }
        }
        .onChange(of: focus) { if focus != nil { showsInspector = true } }
        .onAppear { if videos.candidates.isEmpty { videos.refresh() } }
        .sheet(item: $preview) { AssetPreview(asset: $0.asset) }
        .confirmationDialog("Delete this \(confirmDelete?.mediaKind == .video ? "video" : "item")?",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            presenting: confirmDelete) { a in
            Button("Delete \(DS.size(a.knownBytes))", role: .destructive) { delete(a) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It goes to Recently Deleted in Photos.")
        }
        .alert("Couldn't delete", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
            Button("OK") {}
        } message: {
            Text(deleteError ?? "")
        }
        .navigationTitle("Photos")
    }

    /// What can be done about the item: shrink it (videos Reclaim can re-encode) or delete it.
    @ViewBuilder
    private func actions(_ a: AssetRecord) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            if a.mediaKind == .video, let c = videos.candidates.first(where: { $0.id == a.localIdentifier }) {
                if let why = c.excludedBecause {
                    Text("Can't be made smaller: \(why)").font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                } else {
                    Button { makeSmaller(a) } label: {
                        Label(videos.after(c).map { "Make Smaller · saves ~\(DS.size(max(0, c.bytes - $0)))" } ?? "Make Smaller",
                              systemImage: "arrow.down.right.and.arrow.up.left")
                            .frame(maxWidth: .infinity)
                    }
                    .primaryAction()
                }
            } else if a.mediaKind == .video {
                Button {} label: {
                    Label("Make Smaller", systemImage: "arrow.down.right.and.arrow.up.left").frame(maxWidth: .infinity)
                }
                .primaryAction()
                .disabled(true)
                .help(TestSetGuard.isLifted ? "" : "For now Reclaim only shrinks videos in “\(TestSetGuard.trialAlbumTitle)”.")
            }
            Button(role: .destructive) { confirmDelete = a } label: {
                Label("Delete", systemImage: "trash").frame(maxWidth: .infinity)
            }
            .secondaryAction()
            .disabled(deleting || !focusAllowed)
            .help(focusAllowed ? "" : "For now Reclaim only deletes test copies in “\(TestSetGuard.albumTitle)”.")
        }
        .task(id: a.localIdentifier) {
            guard !TestSetGuard.isLifted else { focusAllowed = true; return }
            let id = a.localIdentifier
            focusAllowed = false
            focusAllowed = await Task.detached(priority: .utility) { TestSetGuard.allowed([id]).contains(id) }.value
        }
    }

    /// Opens Make Videos Smaller on this video.
    private func makeSmaller(_ a: AssetRecord) {
        videos.pendingFocus = a.localIdentifier
        nav.section = .videos
    }

    /// Reclaim's confirmation came first; Photos asks again, then the item goes to Recently Deleted.
    private func delete(_ a: AssetRecord) {
        let id = a.localIdentifier, bytes = a.knownBytes
        deleting = true
        Task {
            let outcome = await Task.detached { () -> Result<TriageRemover.Result, Error> in
                do { return .success(try await TriageRemover().remove([id], bytes: [id: bytes], note: "deleted from Largest Items")) }
                catch { return .failure(error) }
            }.value
            deleting = false
            switch outcome {
            case .success(let r) where r.removed.contains(id):
                deleted.insert(id)
                if focus == id { focus = nil }
                clutter.refreshAllowed()
                model.rescanPhotos()
            case .success(let r):
                if let why = r.skipped[id] { deleteError = "Reclaim left it alone: \(why)." }
            case .failure(let e):
                deleteError = e.localizedDescription
            }
        }
    }

    private func content(_ b: PhotosBreakdown) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                StorageHeader(value: DS.size(b.total.bytes),
                              label: "in \(b.total.count.formatted()) items · \(DS.size(b.total.bytes - b.localBytes)) only in iCloud")
                StorageBar(segments: segments(b))
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 40) { byType(b).frame(minWidth: 320); byYear(b).frame(minWidth: 360) }
                    VStack(alignment: .leading, spacing: 36) { byType(b); byYear(b) }
                }
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    SectionHeader("Largest Items")
                    MediaGrid(items: b.largest.filter { !deleted.contains($0.localIdentifier) }.map(Item.init),
                              selection: .constant([]), focus: $focus,
                              isSelectable: false, minTileWidth: 140, onPreview: { preview = $0 }) { item, _ in
                        let a = item.asset
                        MediaTile(title: DS.size(a.knownBytes), subtitle: a.creationDate?.formatted(date: .abbreviated, time: .omitted),
                                  duration: a.mediaKind == .video ? duration(a.duration) : nil, isFavorite: a.isFavorite,
                                  showsCheck: false, aspectRatio: 1) {
                            Thumbnail(id: a.localIdentifier, pixels: 300)
                        }
                    }
                }
            }
            .padding(.horizontal, DS.Space.page).padding(.vertical, DS.Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func byType(_ b: PhotosBreakdown) -> some View {
        var rows = b.byCategory.sorted { $0.value.bytes > $1.value.bytes }
            .map { TypeTable.Row(name: $0.key.rawValue, count: $0.value.count, bytes: $0.value.bytes) }
        if b.sharedAlbums.count > 0 {
            rows.append(.init(name: "Shared Albums", count: b.sharedAlbums.count, bytes: b.sharedAlbums.bytes,
                              note: "Not counted in the total above"))
        }
        return VStack(alignment: .leading, spacing: DS.Space.m) {
            SectionHeader("By Type")
            TypeTable(rows: rows)
        }
    }

    private func byYear(_ b: PhotosBreakdown) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            SectionHeader("By Year").help(yearNote(b) ?? "")
            YearChart(years: b.byYear.filter { $0.key != 0 }.sorted { $0.key < $1.key }.map { ($0.key, $0.value.bytes) })
        }
    }

    private func segments(_ b: PhotosBreakdown) -> [StorageBar.Segment] {
        let videoCats: [PhotosBreakdown.Category] = [.videos, .sloMo, .cinematic, .screenRecordings, .spatial]
        let video = videoCats.reduce(Int64(0)) { $0 + (b.byCategory[$1]?.bytes ?? 0) }
        let live = b.byCategory[.livePhotos]?.bytes ?? 0
        let photos = b.byCategory[.photos]?.bytes ?? 0
        let other = max(0, b.total.bytes - video - live - photos)
        return [.init(label: "Videos", bytes: video, color: DS.Color.photos),
                .init(label: "Live Photos", bytes: live, color: DS.Color.livePhotos),
                .init(label: "Photos", bytes: photos, color: DS.Color.messages),
                .init(label: "Other", bytes: other, color: DS.Color.other)].filter { $0.bytes > 0 }
    }

    private func yearNote(_ b: PhotosBreakdown) -> String? {
        guard let undated = b.byYear[0], undated.count > 0 else { return nil }
        return "\(undated.count.formatted()) items (\(DS.size(undated.bytes))) have no date and aren't shown."
    }
}

struct AssetTile: View {
    let asset: AssetRecord
    let isSelected: Bool
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 4) {
            Rectangle().fill(.quaternary)
                .frame(width: 120, height: 120)
                .overlay {
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .bottomLeading) {
                    if asset.mediaKind == .video {
                        Text(duration(asset.duration))
                            .font(DS.Font.badge).padding(.horizontal, 5).padding(.vertical, 2)
                            .glassCapsule()
                            .padding(4)
                    }
                }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 3))
            Text(bytes(asset.knownBytes)).font(DS.Font.label.monospacedDigit())
        }
        .task(id: asset.localIdentifier) {
            image = await PhotoLibraryAccess.thumbnail(localIdentifier: asset.localIdentifier, pixels: 240)
        }
    }
}

func duration(_ seconds: Double) -> String {
    let s = Int(seconds.rounded())
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

/// The item the panel shows: a big look at it, what it is, and what can be done about it.
struct AssetDetail<Actions: View>: View {
    let asset: AssetRecord
    let onPreview: () -> Void
    @ViewBuilder var actions: Actions
    @State private var image: CGImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                Button(action: onPreview) {
                    ZStack {
                        Rectangle().fill(.quaternary)
                        if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
                        else { ProgressView() }
                        if asset.mediaKind == .video {
                            Image(systemName: "play.fill").font(.system(size: 22)).floatingControl(size: 56)
                        }
                    }
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.tile))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Preview")

                VStack(alignment: .leading, spacing: 4) {
                    Text(DS.size(asset.knownBytes)).font(.system(size: 28, weight: .bold))
                    Text(summary).font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                }
                let tags = [asset.isFavorite ? "Favorite" : nil, asset.hasAdjustments ? "Edited" : nil,
                            asset.isHidden ? "Hidden" : nil, asset.userAlbumCount > 0 ? "In an album" : nil].compactMap { $0 }
                if !tags.isEmpty {
                    HStack(spacing: DS.Space.s) { ForEach(tags, id: \.self) { StatusTag(text: $0) } }
                }
                actions
            }
            .padding()
        }
        .task(id: asset.localIdentifier) {
            image = nil
            image = await PhotoLibraryAccess.thumbnail(localIdentifier: asset.localIdentifier, pixels: 800)
        }
    }

    /// "Video · 3:19 · Nov 6, 2022"
    private var summary: String {
        [PhotosBreakdown.category(of: asset).rawValue.singular,
         asset.mediaKind == .video ? duration(asset.duration) : nil,
         asset.creationDate?.formatted(date: .abbreviated, time: .omitted)].compactMap { $0 }.joined(separator: " · ")
    }
}

private extension String {
    /// "Videos" → "Video", "Live Photos" → "Live Photo"; category names are plural.
    var singular: String { hasSuffix("s") ? String(dropLast()) : self }
}

/// A large look at one item: photos at full size, videos streamed from the library and playing.
struct AssetPreview: View {
    let id: String
    let isVideo: Bool
    let bytes: Int64
    let date: Date?
    @State private var image: CGImage?
    @State private var player = AVPlayer()
    @State private var videoReady = false
    @Environment(\.dismiss) private var dismiss

    init(asset: AssetRecord) {
        self.init(id: asset.localIdentifier, isVideo: asset.mediaKind == .video, bytes: asset.knownBytes, date: asset.creationDate)
    }

    init(id: String, isVideo: Bool, bytes: Int64, date: Date?) {
        self.id = id; self.isVideo = isVideo; self.bytes = bytes; self.date = date
    }

    var body: some View {
        VStack(spacing: DS.Space.l) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                Text(DS.size(bytes)).font(DS.Font.headline).monospacedDigit()
                Text(date?.formatted(date: .long, time: .shortened) ?? "")
                    .font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                Spacer()
                Button("Done") { dismiss() }.primaryAction().keyboardShortcut(.defaultAction)
            }
            ZStack {
                Rectangle().fill(.black.opacity(0.04))
                if isVideo && videoReady {
                    SystemPlayerView(player: player)
                } else if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    ProgressView()
                }
            }
        }
        .padding(DS.Space.xl)
        .frame(minWidth: 900, idealWidth: 1100, minHeight: 700, idealHeight: 820)
        .task {
            if isVideo, let a = try? await PhotosVideo.asset(id, preview: true), !Task.isCancelled {
                player.replaceCurrentItem(with: AVPlayerItem(asset: a))
                videoReady = true
                player.play()
            }
            if image == nil, !videoReady {
                image = await PhotoLibraryAccess.thumbnail(localIdentifier: id, pixels: 2000)
            }
        }
        .background { if isVideo { SpacePlaysVideo(player: videoReady ? player : nil) } }
        .onDisappear {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
    }
}
