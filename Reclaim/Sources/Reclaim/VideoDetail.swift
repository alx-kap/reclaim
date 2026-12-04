import AVKit
import SwiftUI
import ReclaimCore

/// Detail column for one video: what it is, its quality choice and preview, and the steps
/// Reclaim takes, animated as they happen.
struct VideoDetail: View {
    @Bindable var model: VideosModel
    let video: VideoCandidate
    @State private var comparing = false
    @State private var confirmUndo = false

    private var playbackAsset: AVAsset? {
        if case .ready(let a, _, _) = model.playback[video.id] { return a }
        return nil
    }

    private var fullReady: (AVAsset, AVAsset, Int64)? {
        if case .ready(let o, let n, let b) = model.fullCompare[video.id] { return (o, n, b) }
        return nil
    }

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
                    HStack {
                        Button {
                            model.loadPlayback(video.id)
                        } label: {
                            if case .loading = model.playback[video.id] {
                                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Loading…") }
                            } else {
                                Label("Play", systemImage: "play.fill")
                            }
                        }
                        .disabled({ if case .loading = model.playback[video.id] { true } else { false } }())
                    }
                    if case .failed(let e) = model.playback[video.id] {
                        Label("Couldn't load: \(e)", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                    }
                    Text("The original is in Photos → Recently Deleted for 30 days after you removed it, so it can't be shown next to this one.")
                        .font(.caption).foregroundStyle(.secondary)
                    StepList(current: .done(saved: saved))
                } else {
                    if case .ready = status { readyActions }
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
                CompareSheet(title: "10-second preview", leftTitle: "Original",
                             rightTitle: "\(p.title) · \(Int((r.ratio * 100).rounded()))% of the size",
                             left: AVURLAsset(url: r.original), right: AVURLAsset(url: r.encoded),
                             leftOffset: r.start, length: r.length,
                             footnote: "The same \(Int(r.length.rounded())) seconds from the middle of the video. Look at faces, skin, foliage and dark areas.")
            }
        }
        .sheet(isPresented: Binding(get: { fullReady != nil }, set: { if !$0 { model.closeFullCompare(video.id) } })) {
            if let (original, new, newBytes) = fullReady {
                CompareSheet(title: "Original and new copy", leftTitle: "Original · \(bytes(video.bytes))",
                             rightTitle: "New copy · \(bytes(newBytes))", left: original, right: new,
                             footnote: "Both played from your library. Nothing is removed until you choose Remove Originals.")
            }
        }
        .sheet(isPresented: Binding(get: { playbackAsset != nil }, set: { if !$0 { model.closePlayback(video.id) } })) {
            if let asset = playbackAsset {
                PlayerSheet(title: video.creationDate?.formatted(date: .long, time: .shortened) ?? video.filename,
                            subtitle: "Shrunk copy · \(bytes(video.bytes))", asset: asset)
            }
        }
        .confirmationDialog("Undo this video?", isPresented: $confirmUndo) {
            Button("Delete the New Copy, Keep the Original") { model.undo(video.id) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The new copy goes to Recently Deleted and the original stays as it is. Photos will ask you to confirm.")
        }
    }

    /// Check the finished copy before removing the original, or undo it.
    private var readyActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("New copy is ready and checked", systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.green)
            Text("Watch it next to the original before you remove anything.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button {
                    model.loadFullCompare(video.id)
                } label: {
                    if case .loading = model.fullCompare[video.id] {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Loading…") }
                    } else {
                        Label("Compare Full Video", systemImage: "rectangle.split.2x1")
                    }
                }
                .disabled({ if case .loading = model.fullCompare[video.id] { true } else { false } }())
                Button("Undo…", role: .destructive) { confirmUndo = true }
                    .help("Delete the new copy and keep the original")
            }
            if case .failed(let e) = model.fullCompare[video.id] {
                Label("Couldn't load: \(e)", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(12)
        .background(.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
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
        case .idle, .skipped, .failed, .undoing: (-1, nil, false)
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

/// Two versions of a video side by side: playing in sync, looping, with a shared scrubber,
/// frame stepping and synchronized zoom. Used for the 10-second preview and for the full
/// original vs. new copy of a ready video.
struct CompareSheet: View {
    let title: String
    let leftTitle: String
    let rightTitle: String
    let left: AVAsset
    let right: AVAsset
    /// Where the left video's span starts (the preview sample comes from the middle of the original).
    var leftOffset: Double = 0
    var length: Double?
    var footnote: String
    @Environment(\.dismiss) private var dismiss
    @State private var players = ComparePlayers()
    @State private var zoom: Double = 1
    @State private var pan: CGSize = .zero
    @State private var dragStart: CGSize = .zero

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(title).font(.title3.bold())
                Spacer()
                Picker("Zoom", selection: $zoom) {
                    Text("Fit").tag(1.0)
                    Text("2×").tag(2.0)
                    Text("4×").tag(4.0)
                }
                .pickerStyle(.segmented).frame(width: 160)
                .onChange(of: zoom) { pan = .zero; dragStart = .zero }
                .help("Zoom both sides the same way; drag to look around")
            }
            HStack(spacing: 12) {
                pane(leftTitle, player: players.left)
                pane(rightTitle, player: players.right)
            }
            HStack(spacing: 10) {
                Button { players.toggle() } label: {
                    Image(systemName: players.isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace)).frame(width: 16)
                }
                .keyboardShortcut(.space, modifiers: [])
                .help("Play or pause both (Space)")
                Button { players.step(-1) } label: { Image(systemName: "backward.frame.fill") }
                    .keyboardShortcut(.leftArrow, modifiers: []).help("One frame back (←)")
                Button { players.step(1) } label: { Image(systemName: "forward.frame.fill") }
                    .keyboardShortcut(.rightArrow, modifiers: []).help("One frame forward (→)")
                Slider(value: Binding(get: { players.position }, set: { players.seek(to: $0) }), in: 0...max(players.duration, 0.1))
                Text("\(duration(players.position)) / \(duration(players.duration))")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 90, alignment: .trailing)
            }
            HStack {
                Text(footnote).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 1100, minHeight: 640)
        .onAppear { players.load(left: left, right: right, leftOffset: leftOffset, length: length) }
        .onDisappear { players.stop() }
    }

    private func pane(_ title: String, player: AVPlayer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            GeometryReader { geo in
                // Zoom by sizing the player view (no scale effects on the video layer).
                PlayerView(player: player)
                    .frame(width: geo.size.width * zoom, height: geo.size.height * zoom)
                    .offset(x: pan.width - geo.size.width * (zoom - 1) / 2,
                            y: pan.height - geo.size.height * (zoom - 1) / 2)
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture().onChanged { v in
                guard zoom > 1 else { return }
                pan = CGSize(width: dragStart.width + v.translation.width, height: dragStart.height + v.translation.height)
            }.onEnded { _ in dragStart = pan })
        }
    }
}

/// One video from the library, full length, with the same controls as the comparison.
struct PlayerSheet: View {
    let title: String
    let subtitle: String
    let asset: AVAsset
    @Environment(\.dismiss) private var dismiss
    @State private var player = AVPlayer()
    @State private var position: Double = 0
    @State private var duration: Double = 0
    @State private var isPlaying = false
    @State private var zoom: Double = 1
    @State private var pan: CGSize = .zero
    @State private var dragStart: CGSize = .zero
    @State private var timeObserver: Any?
    @State private var endObserver: NSObjectProtocol?

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title3.bold())
                Text(subtitle).foregroundStyle(.secondary)
                Spacer()
                Picker("Zoom", selection: $zoom) {
                    Text("Fit").tag(1.0); Text("2×").tag(2.0); Text("4×").tag(4.0)
                }
                .pickerStyle(.segmented).frame(width: 160)
                .onChange(of: zoom) { pan = .zero; dragStart = .zero }
            }
            GeometryReader { geo in
                PlayerView(player: player)
                    .frame(width: geo.size.width * zoom, height: geo.size.height * zoom)
                    .offset(x: pan.width - geo.size.width * (zoom - 1) / 2,
                            y: pan.height - geo.size.height * (zoom - 1) / 2)
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture().onChanged { v in
                guard zoom > 1 else { return }
                pan = CGSize(width: dragStart.width + v.translation.width, height: dragStart.height + v.translation.height)
            }.onEnded { _ in dragStart = pan })
            HStack(spacing: 10) {
                Button { toggle() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace)).frame(width: 16)
                }
                .keyboardShortcut(.space, modifiers: [])
                Button { player.pause(); isPlaying = false; player.currentItem?.step(byCount: -1) } label: { Image(systemName: "backward.frame.fill") }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button { player.pause(); isPlaying = false; player.currentItem?.step(byCount: 1) } label: { Image(systemName: "forward.frame.fill") }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Slider(value: Binding(get: { position }, set: { s in
                    position = s
                    player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                }), in: 0...max(duration, 0.1))
                Text("\(Reclaim.duration(position)) / \(Reclaim.duration(duration))")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 90, alignment: .trailing)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 800, minHeight: 640)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private func toggle() {
        if isPlaying { player.pause() } else { player.play() }
        isPlaying.toggle()
    }

    private func start() {
        let item = AVPlayerItem(asset: asset)
        player.replaceCurrentItem(with: item)
        Task { duration = (try? await asset.load(.duration).seconds) ?? 0 }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { t in
            position = t.seconds
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { _ in
            player.seek(to: .zero); player.play()
        }
        player.play(); isPlaying = true
    }

    private func stop() {
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }
}

@MainActor @Observable
final class ComparePlayers {
    let left = AVPlayer()
    let right = AVPlayer()
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private var offset: Double = 0
    private var observers: [NSObjectProtocol] = []
    private var timeObserver: Any?

    func load(left a: AVAsset, right b: AVAsset, leftOffset: Double, length: Double?) {
        offset = leftOffset
        let ai = AVPlayerItem(asset: a), bi = AVPlayerItem(asset: b)
        if let length {
            ai.forwardPlaybackEndTime = time(leftOffset + length)
            bi.forwardPlaybackEndTime = time(length)
        }
        left.replaceCurrentItem(with: ai)
        right.replaceCurrentItem(with: bi)
        left.isMuted = true
        right.isMuted = true
        Task {
            let d = try? await b.load(.duration).seconds
            duration = length ?? d ?? 0
        }
        observers.append(NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: bi, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.seek(to: 0, thenPlay: true) }
        })
        timeObserver = right.addPeriodicTimeObserver(forInterval: time(0.1), queue: .main) { [weak self] t in
            Task { @MainActor in self?.position = t.seconds }
        }
        seek(to: 0, thenPlay: true)
    }

    func toggle() { isPlaying ? pause() : play() }
    /// Starts both on the same host-clock tick so they stay frame-aligned (plain `play()` on two
    /// players drifts by however long each takes to start decoding).
    func play() {
        isPlaying = true
        left.automaticallyWaitsToMinimizeStalling = false
        right.automaticallyWaitsToMinimizeStalling = false
        let group = DispatchGroup()
        for p in [left, right] {
            group.enter()
            p.preroll(atRate: 1) { _ in group.leave() }
        }
        group.notify(queue: .main) { [weak self] in
            Task { @MainActor in
                guard let self, self.isPlaying else { return }
                let start = CMClockGetTime(CMClockGetHostTimeClock()) + CMTime(seconds: 0.05, preferredTimescale: 600)
                self.left.setRate(1, time: .invalid, atHostTime: start)
                self.right.setRate(1, time: .invalid, atHostTime: start)
            }
        }
    }
    func pause() { left.pause(); right.pause(); isPlaying = false }

    /// Seeks both to the same moment (exactly, so frames match).
    func seek(to seconds: Double, thenPlay: Bool = false) {
        let wasPlaying = thenPlay || isPlaying
        pause()
        position = seconds
        let group = DispatchGroup()
        group.enter(); group.enter()
        left.seek(to: time(offset + seconds), toleranceBefore: .zero, toleranceAfter: .zero) { _ in group.leave() }
        right.seek(to: time(seconds), toleranceBefore: .zero, toleranceAfter: .zero) { _ in group.leave() }
        group.notify(queue: .main) { [weak self] in
            Task { @MainActor in if wasPlaying { self?.play() } }
        }
    }

    func step(_ frames: Int) {
        pause()
        left.currentItem?.step(byCount: frames)
        right.currentItem?.step(byCount: frames)
    }

    func stop() {
        pause()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let timeObserver { right.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }

    private func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }
}

/// A bare AVPlayerLayer that asks for high dynamic range. Layers default to standard (SDR)
/// range on this macOS, which made HDR/Dolby Vision video look washed out in the comparison.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    final class LayerView: NSView {
        let playerLayer = AVPlayerLayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer = CALayer()
            layer?.backgroundColor = NSColor.black.cgColor
            playerLayer.videoGravity = .resizeAspect
            if #available(macOS 26.0, *) {
                playerLayer.preferredDynamicRange = .high
            } else {
                playerLayer.wantsExtendedDynamicRangeContent = true
            }
            layer?.addSublayer(playerLayer)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() {
            super.layout()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> LayerView {
        let v = LayerView()
        v.playerLayer.player = player
        return v
    }
    func updateNSView(_ v: LayerView, context: Context) { if v.playerLayer.player !== player { v.playerLayer.player = player } }
}
