import AVFoundation
import SwiftUI
import ReclaimCore

/// A Messages attachment next to the Photos item it matched. Read-only on both sides.
struct MatchCompareSheet: View {
    @Environment(AuditModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let attachment: AttachmentRecord
    let match: PhotosMatcher.Match

    @State private var mine: AVPlayer?
    @State private var theirs: AVPlayer?
    @State private var isPlaying = false

    private var asset: AssetRecord? { model.photos?.assets.first { $0.localIdentifier == match.assetID } }
    private var isVideo: Bool { attachment.kind == .video }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 1) {
                pane(title: "Messages", detail: messagesDetail) {
                    if isVideo { if let p = mine { SystemPlayerView(player: p) } else { ProgressView() } }
                    else { MatchImage(source: .file(attachment.path ?? "")) }
                }
                pane(title: "Photos", detail: photosDetail) {
                    if isVideo, let p = theirs { SystemPlayerView(player: p) }
                    else { MatchImage(source: .asset(match.assetID)) }
                }
            }
            .background(.separator)
            Divider()
            HStack {
                Label(methodTitle, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .help(match.correlation.map { String(format: "Pixel correlation %.4f", $0) } ?? "")
                Spacer()
                if isVideo {
                    Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill", action: togglePlay)
                        .disabled(mine == nil)
                }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(minWidth: 1100, minHeight: 680)
        .task { await loadPlayers() }
        .onDisappear { mine?.pause(); theirs?.pause() }
    }

    private func pane<Content: View>(title: String, detail: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(detail).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black)
        }
        .background(.background)
    }

    private var methodTitle: String {
        switch match.method {
        case .identicalFile: "Identical file"
        case .samePicture: "Same picture"
        case .sameVideoFrame: "Same video"
        case .sameVideoMetadata: "Same date and length"
        }
    }

    private var messagesDetail: String {
        [bytes(attachment.bytes), attachment.date?.formatted(date: .abbreviated, time: .shortened)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private var photosDetail: String {
        guard let a = asset else { return "" }
        let primary: ResourceRecord.Kind = a.mediaKind == .video ? .video : .photo
        return [a.resources.first { $0.kind == primary }?.bytes.map(bytes),
                "\(a.pixelWidth)×\(a.pixelHeight)",
                a.creationDate?.formatted(date: .abbreviated, time: .shortened)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func loadPlayers() async {
        guard isVideo, let path = attachment.path else { return }
        let left = AVPlayer(url: URL(fileURLWithPath: path))
        await left.seek(to: .zero)            // shows the first frame before Play
        mine = left
        guard let asset = try? await PhotosVideo.asset(match.assetID, preview: true) else { return }
        let right = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        right.isMuted = true
        if let mine, isPlaying {
            await right.seek(to: mine.currentTime())
            right.play()
        }
        theirs = right
    }

    private func togglePlay() {
        if isPlaying { mine?.pause(); theirs?.pause() }
        else {
            if let mine, let theirs { theirs.seek(to: mine.currentTime()) }
            mine?.play(); theirs?.play()
        }
        isPlaying.toggle()
    }
}

/// A large render of an attachment file or a Photos item.
struct MatchImage: View {
    enum Source: Hashable { case file(String), asset(String) }
    let source: Source
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else if failed {
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .task(id: source) {
            switch source {
            case .file(let p): image = try? await FeaturePrints.image(ofFile: p, isVideo: false, side: 1600)
            case .asset(let id): image = try? await FeaturePrints.image(ofAsset: id, side: 1600)
            }
            failed = image == nil
        }
    }
}
