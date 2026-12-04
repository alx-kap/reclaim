import AppKit
import Charts
import SwiftUI
import ReclaimCore

struct PhotosView: View {
    @Environment(AuditModel.self) private var model
    @State private var selected: AssetRecord?

    var body: some View {
        DetailColumn(isPresented: selected != nil, close: { selected = nil }) {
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
        } detail: {
            if let selected { AssetDetail(asset: selected) }
        }
    }

    private func content(_ b: PhotosBreakdown) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Photos").font(.largeTitle.bold())
                HStack(spacing: 12) {
                    StatTile(label: "Your library", value: bytes(b.total.bytes), detail: "\(b.total.count.formatted()) items")
                    StatTile(label: "Videos", value: bytes(videoBytes(b)),
                             detail: "\(Int((Double(videoBytes(b)) / Double(max(b.total.bytes, 1)) * 100).rounded()))% of the library")
                    StatTile(label: "Only in iCloud", value: bytes(b.total.bytes - b.localBytes),
                             detail: "\(bytes(b.localBytes)) also on this Mac")
                    StatTile(label: "Shared Albums", value: bytes(b.sharedAlbums.bytes),
                             detail: "\(b.sharedAlbums.count.formatted()) items, not counted above")
                }
                Card(title: "By type") {
                    let rows = b.byCategory.sorted { $0.value.bytes > $1.value.bytes }
                    let top = rows.first?.value.bytes ?? 1
                    VStack(spacing: 10) {
                        ForEach(rows, id: \.key) { cat, t in
                            SizeBarRow(label: cat.rawValue, value: t.bytes, count: t.count, fraction: Double(t.bytes) / Double(top))
                        }
                    }
                }
                Card(title: "By year", subtitle: yearNote(b)) {
                    let years = b.byYear.filter { $0.key != 0 }.sorted { $0.key < $1.key }
                    Chart(years, id: \.key) { year, t in
                        BarMark(x: .value("Year", String(year)), y: .value("GB", gb(t.bytes)))
                            .foregroundStyle(Color.accentColor.gradient)
                    }
                    .chartYAxisLabel("GB")
                    .frame(height: 200)
                }
                Card(title: "Largest items", subtitle: "The \(b.largest.count) biggest items in your library. Click one for details.") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 10)], spacing: 10) {
                        ForEach(b.largest, id: \.localIdentifier) { asset in
                            AssetTile(asset: asset, isSelected: selected?.localIdentifier == asset.localIdentifier)
                                .onTapGesture { selected = asset }
                        }
                    }
                }
            }
            .padding(24)
        }
    }

    private func videoBytes(_ b: PhotosBreakdown) -> Int64 {
        let videoCats: [PhotosBreakdown.Category] = [.videos, .sloMo, .cinematic, .screenRecordings]
        return videoCats.reduce(0) { $0 + (b.byCategory[$1]?.bytes ?? 0) }
    }

    private func yearNote(_ b: PhotosBreakdown) -> String? {
        guard let undated = b.byYear[0], undated.count > 0 else { return nil }
        return "\(undated.count.formatted()) items (\(bytes(undated.bytes))) have no date and aren't shown."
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
                .clipShape(RoundedRectangle(cornerRadius: 8))

                Text(bytes(asset.knownBytes)).font(.title.bold())
                LabeledContent("Type", value: PhotosBreakdown.category(of: asset).rawValue)
                if let d = asset.creationDate { LabeledContent("Date", value: d.formatted(date: .long, time: .shortened)) }
                LabeledContent("Size", value: "\(asset.pixelWidth) × \(asset.pixelHeight)")
                if asset.mediaKind == .video { LabeledContent("Length", value: duration(asset.duration)) }
                LabeledContent("In albums", value: "\(asset.userAlbumCount)")
                let flags = [asset.isFavorite ? "Favorite" : nil, asset.isHidden ? "Hidden" : nil, asset.hasAdjustments ? "Edited" : nil].compactMap { $0 }
                if !flags.isEmpty { LabeledContent("Flags", value: flags.joined(separator: ", ")) }

                Text("Files").font(.headline).padding(.top, 6)
                ForEach(Array(asset.resources.enumerated()), id: \.offset) { _, r in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(r.filename).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(r.bytes.map(bytes) ?? "unknown").monospacedDigit()
                        }
                        Text("\(resourceName(r.kind)) · \(r.isLocal == true ? "on this Mac" : "iCloud only")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
                Text("Find it in Photos by its date; Photos has no way for other apps to open an item.")
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 6)
            }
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
