import AVKit
import SwiftUI
import ReclaimCore

/// Detail column for one video: what it is, its quality choice and preview, and the steps
/// Reclaim takes, animated as they happen.
struct VideoDetail: View {
    @Bindable var model: VideosModel
    let video: VideoCandidate
    @State private var comparing = false

    var body: some View {
        let status = model.status(of: video.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Thumbnail(id: video.id, pixels: 800)
                    .aspectRatio(CGFloat(max(video.pixelWidth, 1)) / CGFloat(max(video.pixelHeight, 1)), contentMode: .fit)
                    .frame(maxHeight: 260)
                    .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text(video.creationDate?.formatted(date: .long, time: .shortened) ?? video.filename).font(.headline)
                    Text("\(video.resolution.rawValue) · \(video.pixelWidth) × \(video.pixelHeight) · \(duration(video.duration)) · \(bytes(video.bytes))")
                        .font(.callout).foregroundStyle(.secondary)
                }

                if let why = video.excludedBecause, model.shrunk[video.id] == nil {
                    Label(why, systemImage: "info.circle").foregroundStyle(.secondary)
                    Text("Reclaim leaves these videos as they are.").font(.callout).foregroundStyle(.secondary)
                } else if let saved = model.shrunk[video.id] {
                    Label("Shrunk by Reclaim, \(bytes(saved)) saved", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    StepList(current: .done(saved: saved))
                } else {
                    quality(status)
                    preview
                    Divider()
                    Text("What happens").font(.headline)
                    StepList(current: status)
                    Divider()
                    kept
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $comparing) {
            if case .ready(let r, let p) = model.previews[video.id] {
                CompareSheet(result: r, preset: p, originalBytes: video.bytes)
            }
        }
    }

    @ViewBuilder
    private func quality(_ status: VideosModel.Status) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Quality for this video").font(.headline)
            Picker("Quality", selection: Binding(
                get: { model.overrides[video.id] ?? model.defaultPreset },
                set: { model.overrides[video.id] = $0 == model.defaultPreset ? nil : $0 })) {
                ForEach(ReencodeProfile.Preset.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .disabled(!status.isStartable)
            if let est = model.after(video) {
                Text(model.isMeasured(video) ? "New copy: \(bytes(est)), saving \(bytes(video.bytes - est))."
                                             : "About \(bytes(est)) after, saving ~\(bytes(video.bytes - est)).")
                    .font(.callout).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: est)
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        let chosen = model.preset(for: video.id)
        VStack(alignment: .leading, spacing: 8) {
            switch model.previews[video.id] {
            case .none:
                Button { model.makePreview(video.id) } label: { Label("Preview Quality", systemImage: "eye") }
                Text("Encodes 10 seconds so you can compare it with the original. Nothing changes in Photos.")
                    .font(.caption).foregroundStyle(.secondary)
            case .working(let text, let f):
                HStack {
                    ProgressRing(fraction: f).frame(width: 16, height: 16)
                    Text(text).font(.callout).foregroundStyle(.secondary).contentTransition(.opacity)
                    Spacer()
                    Button("Cancel") { model.cancelPreview(video.id) }.buttonStyle(.link)
                }
            case .ready(let r, let p):
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(p.title): \(verdict(r.ssim))").font(.callout.weight(.medium))
                        Text("Sample came out at \(Int((r.ratio * 100).rounded()))% of the original’s size.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Compare…") { comparing = true }
                }
                if p != chosen {
                    Button { model.makePreview(video.id) } label: { Label("Preview \(chosen.title)", systemImage: "arrow.clockwise") }
                        .buttonStyle(.link)
                }
            case .failed(let e):
                Label("Preview didn't work", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).help(e)
                Button("Try Again") { model.makePreview(video.id) }.buttonStyle(.link)
            }
        }
        .animation(.snappy, value: previewKey)
    }

    private var previewKey: String {
        switch model.previews[video.id] {
        case .none: "none"
        case .working: "working"
        case .ready(_, let p): "ready-\(p.rawValue)"
        case .failed: "failed"
        }
    }

    private func verdict(_ ssim: Double) -> String {
        ssim >= 0.97 ? "hard to tell apart" : ssim >= 0.94 ? "very close to the original" : "differences may be visible"
    }

    private var kept: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Kept on the new copy").font(.headline)
            ForEach(keptItems, id: \.self) { item in
                Label(item, systemImage: "checkmark").font(.callout)
            }
            Text("Not carried: People names, captions, Memories. Edited videos are never touched.")
                .font(.caption).foregroundStyle(.secondary).padding(.top, 2)
        }
    }

    private var keptItems: [String] {
        var items = ["Date and time", "Sound, untouched"]
        if video.hasLocation { items.append("Location") }
        if video.isFavorite { items.append("Favorite") }
        if video.albumCount > 0 { items.append("Albums (\(video.albumCount))") }
        items.append("HDR and Dolby Vision")
        return items
    }
}

// MARK: - Steps

/// The replace process as a checklist; the current step animates.
struct StepList: View {
    let current: VideosModel.Status

    private struct Step: Identifiable {
        let id: Int
        let title: String
        let detail: String
    }

    private let steps: [Step] = [
        .init(id: 0, title: "Download the original", detail: "From iCloud, into a temporary folder"),
        .init(id: 1, title: "Re-encode", detail: "HEVC on this Mac’s media engine"),
        .init(id: 2, title: "Check the new file", detail: "Plays, same length, date and location, quality"),
        .init(id: 3, title: "Add to Photos", detail: "Same date, location, favorite and albums"),
        .init(id: 4, title: "Verify in Photos", detail: "Compared with the original"),
        .init(id: 5, title: "Remove the original", detail: "After you review · Recently Deleted for 30 days"),
    ]

    private var position: (index: Int, fraction: Double?, active: Bool) {
        switch current {
        case .idle, .skipped, .failed: (-1, nil, false)
        case .waiting: (0, nil, false)
        case .working(let p, let f):
            switch p {
            case .downloading: (0, f, true)
            case .encoding: (1, f, true)
            case .checkingFile: (2, nil, true)
            case .adding: (3, nil, true)
            case .checkingItem: (4, nil, true)
            case .finished: (5, nil, false)
            }
        case .ready: (5, nil, false)
        case .removing: (5, nil, true)
        case .done: (6, nil, false)
        }
    }

    var body: some View {
        let pos = position
        VStack(alignment: .leading, spacing: 0) {
            ForEach(steps) { step in
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 0) {
                        icon(step.id, pos).frame(width: 18, height: 18)
                        if step.id < steps.count - 1 {
                            Rectangle().fill(step.id < pos.index ? Color.green : Color.secondary.opacity(0.25))
                                .frame(width: 2, height: 22)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(step.title).font(.callout.weight(step.id == pos.index ? .semibold : .regular))
                            .foregroundStyle(step.id <= pos.index || pos.index < 0 ? .primary : .secondary)
                        Text(step.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if case .failed(let why) = current {
                Label(why, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange).padding(.top, 8)
                Text("Nothing was removed. You can try again.").font(.caption).foregroundStyle(.secondary)
            }
            if case .skipped(let why) = current {
                Label("Skipped: \(why)", systemImage: "forward.fill").font(.caption).foregroundStyle(.secondary).padding(.top, 8)
            }
        }
        .animation(.snappy, value: pos.index)
    }

    @ViewBuilder
    private func icon(_ i: Int, _ pos: (index: Int, fraction: Double?, active: Bool)) -> some View {
        if i < pos.index {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                .transition(.scale.combined(with: .opacity))
        } else if i == pos.index && pos.active {
            ProgressRing(fraction: pos.fraction)
        } else if i == pos.index && i == 5 {
            Image(systemName: "hand.raised.circle").foregroundStyle(Color.accentColor)
                .help("Waiting for you to review")
        } else {
            Image(systemName: "circle").foregroundStyle(.tertiary)
        }
    }
}

// MARK: - Compare

/// Original and sample side by side, playing in sync and looping.
struct CompareSheet: View {
    let result: ReencodePreview.Result
    let preset: ReencodeProfile.Preset
    let originalBytes: Int64
    @Environment(\.dismiss) private var dismiss
    @State private var players = ComparePlayers()

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                pane("Original", player: players.original)
                pane("\(preset.title) · \(Int((result.ratio * 100).rounded()))% of the size", player: players.encoded)
            }
            HStack {
                Button { players.toggle() } label: {
                    Label(players.isPlaying ? "Pause" : "Play", systemImage: players.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                }
                .keyboardShortcut(.space, modifiers: [])
                Text("Both play the same \(Int(result.length.rounded())) seconds in sync. Look at faces, skin, foliage and dark areas.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 1000, minHeight: 560)
        .onAppear { players.load(result) }
        .onDisappear { players.stop() }
    }

    private func pane(_ title: String, player: AVPlayer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            PlayerView(player: player)
                .background(.black)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}

@MainActor @Observable
final class ComparePlayers {
    let original = AVPlayer()
    let encoded = AVPlayer()
    private(set) var isPlaying = false
    private var start = CMTime.zero
    private var observers: [NSObjectProtocol] = []

    func load(_ r: ReencodePreview.Result) {
        start = CMTime(seconds: r.start, preferredTimescale: 600)
        let a = AVPlayerItem(url: r.original)
        a.forwardPlaybackEndTime = CMTime(seconds: r.start + r.length, preferredTimescale: 600)
        let b = AVPlayerItem(url: r.encoded)
        original.replaceCurrentItem(with: a)
        encoded.replaceCurrentItem(with: b)
        original.isMuted = true
        encoded.isMuted = true
        original.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
        observers.append(NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: b, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.restart() }
        })
        play()
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        original.play(); encoded.play(); isPlaying = true
    }

    func pause() {
        original.pause(); encoded.pause(); isPlaying = false
    }

    private func restart() {
        original.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
        encoded.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.play() } }
        }
    }

    func stop() {
        pause()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.player = player
        v.controlsStyle = .none
        v.videoGravity = .resizeAspect
        return v
    }
    func updateNSView(_ v: AVPlayerView, context: Context) { v.player = player }
}
