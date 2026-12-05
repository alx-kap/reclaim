import AppKit
import Charts
import SwiftUI
import ReclaimCore

struct PhotosView: View {
    @Environment(AuditModel.self) private var model
    @State private var focus: String?
    @State private var showsInspector = false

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
                ProgressView("Reading your library…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .inspector(isPresented: $showsInspector) {
            Group {
                if let a = model.photosBreakdown?.largest.first(where: { $0.localIdentifier == focus }) {
                    AssetDetail(asset: a)
                } else {
                    ContentUnavailableView("No Item Selected", systemImage: "photo")
                }
            }
            .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
        }
        .toolbar {
            ToolbarItem {
                Button { showsInspector.toggle() } label: { Label("Details", systemImage: "info.circle") }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help("Show details")
            }
        }
        .onChange(of: focus) { if focus != nil { showsInspector = true } }
    }

    private func content(_ b: PhotosBreakdown) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                StorageHeader(title: "Photos", value: DS.size(b.total.bytes),
                              label: "in \(b.total.count.formatted()) items · \(DS.size(b.total.bytes - b.localBytes)) only in iCloud")
                StorageBar(segments: segments(b))
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 40) { byType(b).frame(minWidth: 320); byYear(b).frame(minWidth: 360) }
                    VStack(alignment: .leading, spacing: 36) { byType(b); byYear(b) }
                }
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    SectionHeader("Largest Items")
                    MediaGrid(items: b.largest.map(Item.init), selection: .constant([]), focus: $focus,
                              isSelectable: false, minTileWidth: 140) { item, _ in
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
                            .font(.caption2.bold()).padding(3)
                            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
                            .foregroundStyle(.white).padding(4)
                    }
                }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 3))
            Text(bytes(asset.knownBytes)).font(.caption.monospacedDigit())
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

/// Details of one asset. Photos can't be opened at an item via API, so we show what we know.
struct AssetDetail: View {
    let asset: AssetRecord
    @State private var image: CGImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    Rectangle().fill(.quaternary)
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
                    else { ProgressView() }
                }
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.tile))

                Text(DS.size(asset.knownBytes)).font(.system(size: 28, weight: .bold))
                LabeledContent("Type", value: PhotosBreakdown.category(of: asset).rawValue)
                if let d = asset.creationDate { LabeledContent("Date", value: d.formatted(date: .long, time: .shortened)) }
                LabeledContent("Size", value: "\(asset.pixelWidth) × \(asset.pixelHeight)")
                if asset.mediaKind == .video { LabeledContent("Length", value: duration(asset.duration)) }
                LabeledContent("In albums", value: "\(asset.userAlbumCount)")
                let flags = [asset.isFavorite ? "Favorite" : nil, asset.isHidden ? "Hidden" : nil, asset.hasAdjustments ? "Edited" : nil].compactMap { $0 }
                if !flags.isEmpty { LabeledContent("Flags", value: flags.joined(separator: ", ")) }

                Text("Files").font(DS.Font.headline).padding(.top, 6)
                    .help("Find it in Photos by its date; Photos has no way for other apps to open an item.")
                ForEach(Array(asset.resources.enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(r.filename).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(r.bytes.map(bytes) ?? "unknown").monospacedDigit()
                        }
                        Text("\(resourceName(r.kind)) · \(r.isLocal == true ? "on this Mac" : "iCloud only")")
                            .font(DS.Font.label).foregroundStyle(DS.Color.secondaryText)
                    }
                    .font(DS.Font.body)
                }
            }
            .font(DS.Font.body)
            .padding()
        }
        .task(id: asset.localIdentifier) {
            image = nil
            image = await PhotoLibraryAccess.thumbnail(localIdentifier: asset.localIdentifier, pixels: 800)
        }
    }

    private func resourceName(_ k: ResourceRecord.Kind) -> String {
        switch k {
        case .photo: "Original photo"
        case .video: "Original video"
        case .pairedVideo: "Live Photo video"
        case .fullSizePhoto, .fullSizeVideo, .fullSizePairedVideo: "Edited version"
        case .alternatePhoto: "Alternate (RAW/JPEG pair)"
        case .adjustmentData: "Edit data"
        case .adjustmentBasePhoto, .adjustmentBaseVideo, .adjustmentBasePairedVideo: "Edit base"
        case .audio: "Audio"
        case .photoProxy: "Proxy"
        case .other(let r): "Other (\(r))"
        }
    }
}
