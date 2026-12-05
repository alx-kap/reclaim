import AVKit
import SwiftUI
import ReclaimCore

/// Similar Photos (M4): groups of shots of the same moment, and videos stored more than once.
/// Reclaim marks the shot it would keep; the person has the final say: click a photo to keep or
/// remove it, then Confirm the group (or Keep All). Nothing is removed on this screen.
struct SimilarPhotosView: View {
    @Environment(AuditModel.self) private var audit
    @Bindable var model: SimilarModel
    @State private var showsDone = false
    @State private var focused: String?
    @State private var preview: PreviewTarget?
    @State private var confirmingAll = false
    @State private var confirmingRemove = false

    struct PreviewTarget: Identifiable {
        let groupID: String
        var assetID: String
        var id: String { groupID }
    }

    var body: some View {
        Group {
            if model.groups.isEmpty {
                placeholder
            } else {
                screen
            }
        }
        .onAppear { model.load(from: audit.photos); model.refreshAllowed() }
        .onChange(of: model.doneCount) { model.refreshAllowed() }
        .onChange(of: audit.photos?.scannedAt) { model.load(from: audit.photos) }
    }

    @ViewBuilder private var placeholder: some View {
        switch model.state {
        case .working(let text, let fraction):
            VStack(spacing: DS.Space.l) {
                if let fraction { ProgressView(value: fraction).frame(width: 320) } else { ProgressView() }
                Text(text).font(DS.Font.body).foregroundStyle(DS.Color.secondaryText).monospacedDigit()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ContentUnavailableView("Couldn't Compare Photos", systemImage: "exclamationmark.triangle", description: Text(message))
        case .ready:
            ContentUnavailableView("No Similar Photos", systemImage: "square.on.square")
        case .idle:
            LoadingState(text: "Reading your library…")
        }
    }

    private var lists: (videos: [ScoredGroup], photos: [ScoredGroup]) {
        (model.list(confirmed: showsDone, kind: .videos), model.list(confirmed: showsDone, kind: .photos))
    }

    private var screen: some View {
        let lists = lists
        let order = lists.videos + lists.photos
        return JobScreen(title: "Similar Photos", heroValue: DS.size(model.possibleBytes), heroLabel: "you can free up") {
            StatusTag(text: "Test albums only", kind: .pending).fixedSize()
                .help("For now Reclaim only removes test copies in “\(TestSetGuard.albumTitle)”. You can review everything.")
            Picker("Show", selection: $showsDone.animation(.snappy)) {
                Text("To Review (\(model.toReviewCount.formatted()))").tag(false)
                Text("Done (\(model.doneCount.formatted()))").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        } content: {
            ScrollViewReader { proxy in
                VStack(alignment: .leading, spacing: DS.Space.section) {
                    if order.isEmpty {
                        Text(showsDone ? "No groups confirmed yet" : "Nothing left to review")
                            .font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 160)
                    }
                    if !lists.videos.isEmpty { section("Videos Saved More Than Once", lists.videos) }
                    if !lists.photos.isEmpty { section("Shots of the Same Moment", lists.photos) }
                }
                .focusable()
                .focusEffectDisabled()
                .onKeyPress { press in handleKey(press, order: order, proxy: proxy) }
            }
        } actions: {
            actionBar
        }
        .toolbar {
            ToolbarItem {
                Picker("Sort", selection: $model.sort) {
                    ForEach(SimilarModel.Sort.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu).fixedSize()
                .help("Sort")
            }
        }
        .sheet(item: $preview) { target in
            if let g = model.groups.first(where: { $0.id == target.groupID }) {
                ShotPreview(model: model, group: g, current: target.assetID)
            }
        }
        .confirmationDialog("Remove \(model.removableIDs.count.formatted()) \(model.removableIDs.count == 1 ? "item" : "items")?", isPresented: $confirmingRemove) {
            Button("Remove", role: .destructive) {
                Task { if await model.removeConfirmed() { audit.rescanPhotos() } }
            }
        } message: {
            Text("They go to Recently Deleted in Photos for 30 days. Photos will ask you to confirm.")
        }
        .confirmationDialog("Confirm \(model.toReviewCount.formatted()) groups?", isPresented: $confirmingAll) {
            Button("Confirm All") { withAnimation(.snappy) { model.confirmAll() } }
        } message: {
            Text("Each group keeps what's marked Keep now. Nothing is removed until you choose Remove.")
        }
    }

    private func section(_ title: String, _ groups: [ScoredGroup]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            SectionHeader(title)
            LazyVStack(alignment: .leading, spacing: DS.Space.l) {
                ForEach(groups) { g in
                    GroupCard(model: model, group: g, isFocused: focused == g.id) { id in
                        focused = g.id
                        preview = PreviewTarget(groupID: g.id, assetID: id)
                    }
                    .id(g.id)
                    .simultaneousGesture(TapGesture().onEnded { focused = g.id })
                }
            }
        }
    }

    @ViewBuilder private var actionBar: some View {
        switch model.removeState {
        case .removing:
            ProgressView().controlSize(.small)
            Text("Removing · confirm in Photos’ dialog").font(DS.Font.bodyStrong)
            Spacer()
        case .finished(let r):
            if r.removed.isEmpty {
                Label(r.notRemoved == nil ? "Nothing removed" : "Nothing removed: Photos didn’t confirm", systemImage: "info.circle")
                    .foregroundStyle(DS.Color.secondaryText)
                    .help(r.notRemoved ?? "")
            } else {
                Label("\(r.removed.count.formatted()) removed · \(DS.size(r.freedBytes)) freed", systemImage: "checkmark.circle.fill")
                    .font(DS.Font.bodyStrong).foregroundStyle(DS.Color.freed)
            }
            if !r.skipped.isEmpty {
                Text("\(r.skipped.count) \(r.skipped.count == 1 ? "group" : "groups") left as they were")
                    .foregroundStyle(DS.Color.warning)
                    .help(r.skipped.values.sorted().joined(separator: "\n"))
            }
            Spacer()
            Button("OK") { withAnimation(.snappy) { model.dismissRemoveResult() } }.secondaryAction()
        case .failed(let message):
            Label("Nothing removed", systemImage: "exclamationmark.triangle").foregroundStyle(DS.Color.warning).help(message)
            Text(message).foregroundStyle(DS.Color.secondaryText).lineLimit(1).truncationMode(.tail)
            Spacer()
            Button("OK") { withAnimation(.snappy) { model.dismissRemoveResult() } }.secondaryAction()
        case .idle:
            reviewBar
        }
    }

    @ViewBuilder private var reviewBar: some View {
        let removeCount = model.confirmedRemoveIDs.count
        if removeCount > 0 {
            Text("\(removeCount.formatted()) to remove · \(DS.size(model.confirmedBytes))")
                .font(DS.Font.bodyStrong).monospacedDigit()
                .help(model.heldBackCount > 0 ? "\(model.heldBackCount.formatted()) are outside the test albums and stay for now" : "")
        } else {
            Text(model.toReviewCount > 0 ? "Click a photo to keep or remove it" : "All groups reviewed")
                .foregroundStyle(DS.Color.secondaryText)
        }
        let a = model.agreement
        if a.total > 0 {
            Text("Same pick as Reclaim: \(a.agreed) of \(a.total)")
                .foregroundStyle(DS.Color.secondaryText).monospacedDigit()
                .help("Confirmed groups where you kept exactly what Reclaim suggested")
        }
        Spacer()
        if !showsDone && model.toReviewCount > 0 {
            Button("Confirm All…") { confirmingAll = true }.secondaryAction()
        }
        if !model.removableIDs.isEmpty {
            Button("Remove \(model.removableIDs.count.formatted())…") { confirmingRemove = true }
                .destructiveAction()
                .help("Moves what's marked Remove in confirmed groups to Recently Deleted")
        }
    }

    // MARK: Keyboard: ↑/↓ group · 1–9 toggle a photo · Return confirm · Space look closer

    private func handleKey(_ press: KeyPress, order: [ScoredGroup], proxy: ScrollViewProxy) -> KeyPress.Result {
        guard !order.isEmpty else { return .ignored }
        let index = order.firstIndex { $0.id == focused }
        func move(_ step: Int) {
            let next = index.map { min(max($0 + step, 0), order.count - 1) } ?? 0
            focused = order[next].id
            withAnimation(.snappy) { proxy.scrollTo(order[next].id, anchor: .center) }
        }
        switch press.key {
        case .downArrow: move(1); return .handled
        case .upArrow: move(-1); return .handled
        default: break
        }
        guard let index else { return .ignored }
        let g = order[index]
        switch press.key {
        case .return:
            // The group leaves this list, so the focus moves on to the next one (or back one at the end).
            let next = index + 1 < order.count ? order[index + 1].id : (index > 0 ? order[index - 1].id : nil)
            withAnimation(.snappy) { model.isConfirmed(g) ? model.reopen(g) : model.confirm(g) }
            focused = next
            return .handled
        case .space:
            let start = g.picks.first(where: \.isKeeper)?.assetID ?? g.group.assetIDs[0]
            preview = PreviewTarget(groupID: g.id, assetID: start)
            return .handled
        default:
            if let n = Int(press.characters), n >= 1, n <= min(9, g.group.assetIDs.count) {
                withAnimation(.snappy) { model.toggle(g.group.assetIDs[n - 1], in: g) }
                return .handled
            }
            return .ignored
        }
    }
}

/// One group: its shots with Keep / Remove marks, and Confirm.
private struct GroupCard: View {
    let model: SimilarModel
    let group: ScoredGroup
    let isFocused: Bool
    let onPreview: (String) -> Void

    var body: some View {
        let keep = model.keep(group)
        let confirmed = model.isConfirmed(group)
        let removeCount = group.group.assetIDs.count - keep.count
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text(model.date(group).formatted(date: .abbreviated, time: .shortened)).font(DS.Font.headline)
                Text("· \(group.group.assetIDs.count) \(group.group.kind == .videos ? "copies" : "photos")")
                    .font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                if model.isChanged(group) {
                    StatusTag(text: "Your choice", kind: .info)
                } else if group.isCloseCall {
                    StatusTag(text: "Close call", kind: .neutral).help("These are about equally good. Keep the one you like.")
                }
                Spacer(minLength: DS.Space.l)
                Text(removeCount == 0 ? "Keeping all" : "Saves \(DS.size(model.removeBytes(group)))")
                    .font(DS.Font.bodyStrong).monospacedDigit()
                    .foregroundStyle(removeCount == 0 ? DS.Color.secondaryText : Color.primary)
            }

            FlowLayout(spacing: DS.Space.m, lineSpacing: DS.Space.m) {
                ForEach(Array(group.group.assetIDs.enumerated()), id: \.element) { i, id in
                    if let asset = model.assets[id] {
                        ShotTile(asset: asset, pick: model.pick(id, in: group), isKept: keep.contains(id),
                                 number: i < 9 ? i + 1 : nil, showsDetails: group.group.kind == .videos,
                                 onToggle: { withAnimation(.snappy) { model.toggle(id, in: group) } },
                                 onPreview: { onPreview(id) })
                    }
                }
            }

            HStack(spacing: DS.Space.m) {
                if confirmed {
                    Label(removeCount == 0 ? "Keeping all" : "Confirmed", systemImage: "checkmark.circle.fill")
                        .font(DS.Font.bodyStrong).foregroundStyle(DS.Color.freed)
                    Spacer()
                    Button("Change") { withAnimation(.snappy) { model.reopen(group) } }.secondaryAction()
                } else {
                    if model.isChanged(group) {
                        Button("Use Reclaim's Pick") { withAnimation(.snappy) { model.reset(group) } }
                            .buttonStyle(.link).font(DS.Font.body)
                    }
                    Spacer()
                    Button("Keep All") { withAnimation(.snappy) { model.keepAll(group) } }.secondaryAction()
                    Button("Confirm") { withAnimation(.snappy) { model.confirm(group) } }.primaryAction()
                }
            }
        }
        .padding(20)
        .background(DS.Color.groupBackground, in: RoundedRectangle(cornerRadius: DS.Radius.group))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.group)
                .strokeBorder(Color.accentColor.opacity(isFocused ? 0.8 : 0), lineWidth: 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(model.date(group).formatted(date: .abbreviated, time: .shortened)), \(group.group.assetIDs.count) items")
    }
}

/// One shot: thumbnail, Keep / Remove mark, and why it stands out.
private struct ShotTile: View {
    let asset: AssetRecord
    let pick: ShotPick?
    let isKept: Bool
    let number: Int?
    let showsDetails: Bool
    let onToggle: () -> Void
    let onPreview: () -> Void
    @State private var isHovering = false

    private static let height: CGFloat = 168

    private var width: CGFloat {
        guard asset.pixelWidth > 0, asset.pixelHeight > 0 else { return Self.height }
        return min(300, max(140, Self.height * CGFloat(asset.pixelWidth) / CGFloat(asset.pixelHeight)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onToggle) {
                Thumbnail(id: asset.localIdentifier, duration: asset.mediaKind == .video ? asset.duration : nil, pixels: 500)
                    .frame(width: width, height: Self.height)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .opacity(isKept ? 1 : 0.5)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: 3).opacity(isKept ? 1 : 0)
                    }
                    .overlay(alignment: .topLeading) { mark.padding(DS.Space.s) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .topTrailing) {
                Button(action: onPreview) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 30, height: 30)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(DS.Space.s)
                .opacity(isHovering ? 1 : 0)
                .help("Look closer (Space)")
                .accessibilityLabel("Look closer")
            }
            .onHover { isHovering = $0 }
            .accessibilityLabel(isKept ? "Keep" : "Remove")
            .accessibilityHint("Click to \(isKept ? "remove" : "keep") this \(asset.mediaKind == .video ? "copy" : "photo")")
            // The magnifier only shows on hover; VoiceOver gets the same thing as an action.
            .accessibilityAction(named: "Look closer", onPreview)

            caption.frame(width: width, alignment: .leading)
        }
    }

    private var mark: some View {
        HStack(spacing: 4) {
            if let number { Text("\(number)").monospacedDigit().opacity(0.75) }
            Image(systemName: isKept ? "checkmark" : "trash")
            Text(isKept ? "Keep" : "Remove")
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(isKept ? Color.accentColor : Color.black.opacity(0.6), in: Capsule())
        .fixedSize()
    }

    @ViewBuilder private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let reasons = pick?.reasons, !reasons.isEmpty {
                Text(reasons.map(\.label).joined(separator: " · "))
                    .font(.system(size: 13, weight: isKept ? .semibold : .regular))
                    .foregroundStyle(isKept ? Color.primary : DS.Color.secondaryText)
                    .lineLimit(2)
            }
            if showsDetails {
                Text("\(DS.size(asset.knownBytes)) · \(asset.creationDate?.formatted(.dateTime.month(.abbreviated).year()) ?? "")")
                    .font(.system(size: 13)).foregroundStyle(DS.Color.secondaryText).lineLimit(1)
            }
        }
    }
}

/// A large look at one shot of a group, with ←/→ through the group and K to keep or remove.
/// Video copies play (streamed from the library, looping); Space plays or pauses.
private struct ShotPreview: View {
    let model: SimilarModel
    let group: ScoredGroup
    @State var current: String
    @State private var image: CGImage?
    @State private var player = AVPlayer()
    @State private var videoReady = false
    @State private var isPlaying = false
    @State private var position: Double = 0
    @State private var duration: Double = 0
    @State private var timeObserver: Any?
    @Environment(\.dismiss) private var dismiss

    private var isVideo: Bool { group.group.kind == .videos }

    var body: some View {
        let ids = group.group.assetIDs
        let index = ids.firstIndex(of: current) ?? 0
        let kept = model.keep(group).contains(current)
        VStack(spacing: DS.Space.l) {
            HStack {
                Text("\(index + 1) of \(ids.count)").font(DS.Font.headline).monospacedDigit()
                if let reasons = model.pick(current, in: group)?.reasons, !reasons.isEmpty {
                    Text(reasons.map(\.label).joined(separator: " · ")).font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                }
                Spacer()
                Button(kept ? "Remove This" : "Keep This") { withAnimation(.snappy) { model.toggle(current, in: group) } }
                    .secondaryAction()
                    .keyboardShortcut("k", modifiers: [])
                    .disabled(kept && model.keep(group).count == 1)
                    .help(kept && model.keep(group).count == 1 ? "A group always keeps one" : "K")
                Button("Done") { dismiss() }.primaryAction().keyboardShortcut(.defaultAction)
            }

            ZStack {
                Rectangle().fill(.black.opacity(0.04))
                if isVideo && videoReady {
                    PlayerView(player: player)
                } else if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    ProgressView()
                }
            }
            .overlay(alignment: .topLeading) {
                Label(kept ? "Keep" : "Remove", systemImage: kept ? "checkmark" : "trash")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(kept ? Color.accentColor : Color.black.opacity(0.6), in: Capsule())
                    .padding(DS.Space.m)
            }
            .overlay(alignment: .leading) { stepButton("chevron.left", key: .leftArrow, disabled: index == 0) { step(-1) } }
            .overlay(alignment: .trailing) { stepButton("chevron.right", key: .rightArrow, disabled: index == ids.count - 1) { step(1) } }

            if isVideo { playbackBar }

            HStack(spacing: DS.Space.s) {
                ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                    Button { current = id } label: {
                        Thumbnail(id: id, pixels: 200).frame(width: 72, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .opacity(model.keep(group).contains(id) ? 1 : 0.4)
                            .overlay {
                                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: id == current ? 3 : 0)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(i + 1) of \(ids.count), \(model.keep(group).contains(id) ? "keep" : "remove")")
                }
            }
        }
        .padding(DS.Space.xl)
        .frame(minWidth: 900, idealWidth: 1100, minHeight: 700, idealHeight: 820)
        .task(id: current) {
            image = nil
            if isVideo { await loadVideo() }
            if image == nil { image = await PhotoLibraryAccess.thumbnail(localIdentifier: current, pixels: 2000) }
        }
        .onAppear {
            guard isVideo else { return }
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { t in
                MainActor.assumeIsolated { position = t.seconds }
            }
        }
        .onDisappear {
            player.pause()
            if let timeObserver { player.removeTimeObserver(timeObserver) }
            player.replaceCurrentItem(with: nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let item = note.object as? AVPlayerItem, item === player.currentItem else { return }
            player.seek(to: .zero); if isPlaying { player.play() }
        }
    }

    private var playbackBar: some View {
        HStack(spacing: DS.Space.s) {
            Button { togglePlayback() } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace)).frame(width: 16)
            }
            .keyboardShortcut(.space, modifiers: [])
            .disabled(!videoReady)
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            Slider(value: Binding(get: { position }, set: { s in
                position = s
                player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }), in: 0...max(duration, 0.1))
            .disabled(!videoReady)
            Text("\(Reclaim.duration(position)) / \(Reclaim.duration(duration))")
                .font(DS.Font.body.monospacedDigit()).foregroundStyle(DS.Color.secondaryText)
                .frame(width: 90, alignment: .trailing)
        }
    }

    private func togglePlayback() {
        if isPlaying { player.pause() } else { player.play() }
        isPlaying.toggle()
    }

    /// Streams the current copy and starts it; the poster frame shows until it's ready.
    private func loadVideo() async {
        player.pause()
        player.replaceCurrentItem(with: nil)
        videoReady = false; position = 0; duration = 0
        guard let asset = try? await PhotosVideo.asset(current, preview: true), !Task.isCancelled else { return }
        duration = (try? await asset.load(.duration).seconds) ?? 0
        guard !Task.isCancelled else { return }
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        videoReady = true
        player.play(); isPlaying = true
    }

    private func step(_ d: Int) {
        let ids = group.group.assetIDs
        guard let i = ids.firstIndex(of: current) else { return }
        current = ids[min(max(i + d, 0), ids.count - 1)]
    }

    /// ←/→ are shortcuts on these buttons, so they work whatever has focus (the video controls take it).
    private func stepButton(_ symbol: String, key: KeyEquivalent, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44).background(.black.opacity(0.45), in: Circle())
        }
        .buttonStyle(.plain).padding(DS.Space.m)
        .keyboardShortcut(key, modifiers: [])
        .opacity(disabled ? 0 : 1).disabled(disabled)
    }
}
