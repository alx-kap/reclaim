import AVKit
import SwiftUI
import ReclaimCore

/// Clutter (M5): categories of things people rarely keep (screenshots, documents, blurry shots,
/// large videos), and months / On This Day, gone through one item at a time with K / D / L / U.
/// Marks delete nothing; Review lists what's marked Delete, and Delete there is confirmed twice.
struct ClutterView: View {
    @Environment(AuditModel.self) private var audit
    @Bindable var model: ClutterModel
    @State private var reviewing = false

    var body: some View {
        Group {
            if model.categories.isEmpty && model.state != .ready {
                placeholder
            } else if let deck = model.deck {
                TriageDeckView(model: model, deck: deck, onReview: { reviewing = true })
            } else {
                overview
            }
        }
        .onAppear { model.load(from: audit.photos); model.refreshAllowed() }
        .onChange(of: audit.photos?.scannedAt) { model.load(from: audit.photos) }
        .onChange(of: model.deleteIDs.count) { model.refreshAllowed() }
        .sheet(isPresented: $reviewing) { ClutterReviewSheet(model: model) }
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
            ContentUnavailableView("Couldn't Look Through Photos", systemImage: "exclamationmark.triangle", description: Text(message))
        case .idle, .ready:
            LoadingState(text: "Reading your library…")
        }
    }

    // MARK: Overview

    @State private var showsAllMonths = false

    private var overview: some View {
        // Large videos are left out, as on Home: shrinking them is the bigger, safer lever.
        let total = ClutterCategory.allCases.filter { $0 != .largeVideos }.reduce(Int64(0)) { $0 + model.bytes(.category($1)) }
        return JobScreen(title: "Clutter", heroValue: DS.size(total), heroLabel: "to look through") {
            StatusTag(text: "Test albums only", kind: .pending).fixedSize()
                .help("For now Reclaim only deletes test copies in “\(TestSetGuard.albumTitle)”. You can go through everything.")
        } content: {
            VStack(alignment: .leading, spacing: DS.Space.section) {
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    SectionHeader("Categories")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: DS.Space.l, alignment: .top)],
                              alignment: .leading, spacing: DS.Space.l) {
                        ForEach(ClutterCategory.allCases) { c in
                            DeckCard(model: model, deck: .category(c)) { model.open(.category(c)) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: DS.Space.l) {
                    SectionHeader(title: "By Date") {
                        if model.months.count > 12 {
                            Button(showsAllMonths ? "Show Fewer" : "Show All") { withAnimation(.snappy) { showsAllMonths.toggle() } }
                                .buttonStyle(.link).font(DS.Font.body)
                        }
                    }
                    GroupedRows {
                        let today = model.ids(.onThisDay)
                        if !today.isEmpty {
                            DeckRow(model: model, deck: .onThisDay, symbol: "calendar") { model.open(.onThisDay) }
                            GroupDivider(inset: 56)
                        }
                        let months = showsAllMonths ? model.months : Array(model.months.prefix(12))
                        ForEach(Array(months.enumerated()), id: \.element.deck) { i, m in
                            if i > 0 { GroupDivider(inset: 56) }
                            DeckRow(model: model, deck: m.deck, symbol: "photo.on.rectangle") { model.open(m.deck) }
                        }
                    }
                }
            }
        } actions: {
            MarkedBar(model: model, onReview: { reviewing = true })
        }
    }
}

/// "12 marked to delete · 340 MB" and Review…, or the result of the last deletion.
private struct MarkedBar: View {
    let model: ClutterModel
    let onReview: () -> Void

    var body: some View {
        switch model.removeState {
        case .finished(let r) where !r.removed.isEmpty:
            Label("\(r.removed.count.formatted()) deleted · \(DS.size(r.freedBytes)) freed", systemImage: "checkmark.circle.fill")
                .font(DS.Font.bodyStrong).foregroundStyle(DS.Color.freed)
            Spacer()
            Button("OK") { withAnimation(.snappy) { model.dismissRemoveResult() } }.secondaryAction()
        default:
            let n = model.deleteIDs.count
            if n > 0 {
                Text("\(n.formatted()) marked to delete · \(DS.size(model.deleteBytes))")
                    .font(DS.Font.bodyStrong).monospacedDigit()
            } else {
                Text("Nothing marked to delete").foregroundStyle(DS.Color.secondaryText)
            }
            Spacer()
            if n > 0 { Button("Review…", action: onReview).primaryAction() }
        }
    }
}

/// A category: a few thumbnails, its name, size and how many are left to go through.
private struct DeckCard: View {
    let model: ClutterModel
    let deck: TriageDeck
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        let ids = model.ids(deck)
        let left = model.queue(deck).count
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Space.m) {
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    GridRow { tile(ids, 0); tile(ids, 1) }
                    GridRow { tile(ids, 2); tile(ids, 3) }
                }
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.tile))
                VStack(alignment: .leading, spacing: 2) {
                    Text(deck.title).font(DS.Font.headline)
                    Text(ids.isEmpty ? "None found" : "\(ids.count.formatted()) · \(DS.size(model.bytes(deck)))")
                        .font(DS.Font.body).foregroundStyle(DS.Color.secondaryText).monospacedDigit()
                    if !ids.isEmpty {
                        Text(left == 0 ? "All done" : left == ids.count ? "Not started" : "\(left.formatted()) left")
                            .font(DS.Font.label).foregroundStyle(left == 0 ? DS.Color.freed : DS.Color.secondaryText)
                    }
                }
            }
            .padding(DS.Space.m)
            .background(isHovering ? DS.Color.hover : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.group))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(ids.isEmpty)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(deck.title), \(ids.count) items, \(left) left")
    }

    @ViewBuilder private func tile(_ ids: [String], _ i: Int) -> some View {
        if i < ids.count { Thumbnail(id: ids[i], pixels: 240) } else { Rectangle().fill(DS.Color.fill) }
    }
}

/// A month or On This Day in the By Date list.
private struct DeckRow: View {
    let model: ClutterModel
    let deck: TriageDeck
    let symbol: String
    let action: () -> Void

    var body: some View {
        let total = model.ids(deck).count
        let left = model.queue(deck).count
        Button(action: action) {
            HStack(spacing: DS.Space.l) {
                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(DS.Color.secondaryText).frame(width: 24)
                Text(deck.title).font(DS.Font.rowTitle)
                Spacer()
                Text("\(total.formatted()) items").foregroundStyle(DS.Color.secondaryText).monospacedDigit()
                Text(left == 0 ? "Done" : left == total ? "" : "\(left.formatted()) left")
                    .foregroundStyle(left == 0 ? DS.Color.freed : DS.Color.secondaryText).monospacedDigit()
                    .frame(width: 90, alignment: .trailing)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .font(DS.Font.body)
            .padding(.horizontal, DS.Space.l).padding(.vertical, DS.Space.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Going through a deck

/// One item at a time: Keep (K), Delete (D), Later (L), Undo (U); Esc goes back.
private struct TriageDeckView: View {
    @Bindable var model: ClutterModel
    let deck: TriageDeck
    let onReview: () -> Void
    @State private var editingAlbums = false

    var body: some View {
        let ids = model.ids(deck)
        let left = model.queue(deck).count
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.l) {
                Button { withAnimation(.snappy) { model.close() } } label: { Label("Clutter", systemImage: "chevron.left") }
                    .keyboardShortcut(.cancelAction)
                    .help("Back (Esc)")
                Text(deck.title).font(DS.Font.title).lineLimit(1)
                Spacer()
                Text(left == 0 ? "All done" : "\(left.formatted()) of \(ids.count.formatted()) left")
                    .font(DS.Font.bodyStrong).foregroundStyle(DS.Color.secondaryText).monospacedDigit()
            }
            .padding(.horizontal, DS.Space.page).padding(.top, DS.Space.xl).padding(.bottom, DS.Space.l)

            ProgressView(value: Double(ids.count - left), total: Double(max(ids.count, 1)))
                .padding(.horizontal, DS.Space.page)

            if let id = model.current, let asset = model.assets[id] {
                TriageItemView(model: model, asset: asset, onEditAlbums: { editingAlbums = true })
                    .id(id)
                    .transition(.asymmetric(insertion: .opacity, removal: .opacity))
            } else {
                finished(total: ids.count)
            }

            PrimaryActionBar { MarkedBar(model: model, onReview: onReview) }
        }
        .onAppear { model.refreshAlbums() }
        .sheet(isPresented: $editingAlbums) { AlbumPinSheet(model: model) }
    }

    private func finished(total: Int) -> some View {
        VStack(spacing: DS.Space.l) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(.white, DS.Color.freed)
            Text(total == 0 ? "Nothing here" : "You’ve gone through \(deck.title)").font(DS.Font.title)
            HStack(spacing: DS.Space.m) {
                if model.canUndo { Button("Undo") { withAnimation(.snappy) { model.undo() } }.secondaryAction().keyboardShortcut("u", modifiers: []) }
                Button("Back to Clutter") { withAnimation(.snappy) { model.close() } }.primaryAction()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The item on screen: big picture (videos play), what it is, and the three choices.
private struct TriageItemView: View {
    let model: ClutterModel
    let asset: AssetRecord
    let onEditAlbums: () -> Void
    @State private var image: CGImage?
    @State private var player: AVPlayer?
    /// The stream being fetched; cancelled when the item leaves the screen.
    @State private var loading: Task<Void, Never>?

    private var isVideo: Bool { asset.mediaKind == .video }

    var body: some View {
        let mark = model.triage.mark(of: asset.localIdentifier)
        VStack(spacing: DS.Space.l) {
            ZStack {
                if let player {
                    SystemPlayerView(player: player)
                } else if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    ProgressView()
                }
                if loading != nil {
                    ProgressView().controlSize(.large)
                } else if isVideo && player == nil {
                    Button { play() } label: {
                        Image(systemName: "play.fill").font(.system(size: 28)).foregroundStyle(.white)
                            .frame(width: 72, height: 72).background(.black.opacity(0.5), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                if mark == .later {
                    StatusTag(text: "Later", kind: .neutral).padding(DS.Space.m)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
                Text(asset.creationDate?.formatted(date: .long, time: .shortened) ?? "No date").font(DS.Font.headline)
                Text(DS.size(asset.knownBytes)).font(DS.Font.body).foregroundStyle(DS.Color.secondaryText).monospacedDigit()
                if isVideo { Text(duration(asset.duration)).font(DS.Font.body).foregroundStyle(DS.Color.secondaryText).monospacedDigit() }
                if asset.isFavorite { StatusTag(text: "Favorite", kind: .info) }
                if asset.hasAdjustments { StatusTag(text: "Edited", kind: .neutral) }
                if asset.userAlbumCount > 0 { StatusTag(text: "In an album", kind: .neutral) }
                if model.testCopies.contains(asset.localIdentifier) { StatusTag(text: "Test copy", kind: .pending) }
            }

            albumRow

            HStack(spacing: DS.Space.m) {
                Button { withAnimation(.snappy) { model.undo() } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .secondaryAction().keyboardShortcut("u", modifiers: []).disabled(!model.canUndo).help("U")
                Spacer()
                choice("Keep", "checkmark", key: "k", .keep)
                choice("Later", "clock", key: "l", .later)
                choice("Delete", "trash", key: "d", .delete)
                Spacer()
                if isVideo {
                    Button { togglePlayback() } label: { Label("Play", systemImage: "playpause.fill") }
                        .secondaryAction().keyboardShortcut(.space, modifiers: []).help("Space")
                } else {
                    Color.clear.frame(width: 80, height: 1)
                }
            }
        }
        .padding(.horizontal, DS.Space.page).padding(.vertical, DS.Space.xl)
        .task(id: asset.localIdentifier) {
            image = await PhotoLibraryAccess.thumbnail(localIdentifier: asset.localIdentifier, pixels: 1600)
        }
        .onDisappear { loading?.cancel(); loading = nil; player?.pause(); player = nil }
    }

    /// Pinned albums on keys 1–9: press a number to file the item there (again to take it out).
    private var albumRow: some View {
        HStack(spacing: DS.Space.s) {
            ForEach(Array(model.pinnedAlbums.enumerated()), id: \.element.id) { i, album in
                let isIn = model.currentAlbums.contains(album.id)
                Button { model.toggleAlbum(key: i + 1) } label: {
                    HStack(spacing: 5) {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(isIn ? .white.opacity(0.8) : DS.Color.secondaryText)
                        Text(album.title).lineLimit(1)
                        if isIn { Image(systemName: "checkmark") }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .foregroundStyle(isIn ? .white : .primary)
                    .background(isIn ? Color.accentColor : DS.Color.fill, in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                .help(isIn ? "In “\(album.title)” · press \(i + 1) to take it out" : "Add to “\(album.title)” (\(i + 1))")
                .accessibilityLabel("\(album.title), \(isIn ? "in album" : "not in album")")
            }
            Button(model.pinnedAlbums.isEmpty ? "File into Albums…" : "Albums…", action: onEditAlbums)
                .buttonStyle(.link).font(DS.Font.body)
            if let error = model.filingError {
                Label(error, systemImage: "exclamationmark.triangle").font(DS.Font.label).foregroundStyle(DS.Color.warning).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: model.currentAlbums)
    }

    private func choice(_ title: String, _ symbol: String, key: KeyEquivalent, _ mark: TriageMark) -> some View {
        Button { withAnimation(.snappy) { model.mark(mark) } } label: {
            Label(title, systemImage: symbol).frame(minWidth: 96)
        }
        .modifier(ChoiceStyle(mark: mark))
        .keyboardShortcut(key, modifiers: [])
        .help(String(key.character).uppercased())
    }

    /// Streams the video and starts it. A second press while it loads does nothing.
    private func play() {
        guard loading == nil, player == nil else { return }
        loading = Task {
            defer { loading = nil }
            guard let av = try? await PhotosVideo.asset(asset.localIdentifier, preview: true), !Task.isCancelled else { return }
            let p = AVPlayer(playerItem: AVPlayerItem(asset: av))
            player = p
            p.play()
        }
    }

    /// Space: starts the video, pauses or resumes it, and plays it again from the start once it has ended.
    private func togglePlayback() {
        guard let player else { play(); return }
        guard loading == nil else { return }
        if player.rate != 0 { player.pause(); return }
        if let item = player.currentItem, item.duration.isNumeric, player.currentTime() >= item.duration - CMTime(seconds: 0.1, preferredTimescale: 600) {
            player.seek(to: .zero)
        }
        player.play()
    }

}

private struct ChoiceStyle: ViewModifier {
    let mark: TriageMark
    func body(content: Content) -> some View {
        switch mark {
        case .delete: content.destructiveAction()
        case .keep: content.primaryAction()
        case .later: content.secondaryAction()
        }
    }
}

// MARK: - Review and delete

/// Everything marked Delete, across all decks. Click an item to keep it instead.
struct ClutterReviewSheet: View {
    @Environment(AuditModel.self) private var audit
    @Environment(\.dismiss) private var dismiss
    let model: ClutterModel
    @State private var selection: Set<String> = []
    @State private var focus: String?
    @State private var confirming = false

    var body: some View {
        let items = model.deleteIDs.compactMap { model.assets[$0] }
            .sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Marked to Delete").font(DS.Font.title)
                Spacer()
                Text("\(items.count.formatted()) · \(DS.size(model.deleteBytes))").font(DS.Font.bodyStrong).monospacedDigit()
            }
            .padding(DS.Space.xl)
            ScrollView {
                if items.isEmpty {
                    Text("Nothing marked to delete").foregroundStyle(DS.Color.secondaryText).frame(maxWidth: .infinity, minHeight: 200)
                }
                MediaGrid(items: items.map(Item.init), selection: $selection, focus: $focus, minTileWidth: 150) { item, isSelected in
                    MediaTile(title: item.asset.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? "No date",
                              subtitle: DS.size(item.asset.knownBytes),
                              duration: item.asset.mediaKind == .video ? duration(item.asset.duration) : nil,
                              isSelected: isSelected, aspectRatio: 1) {
                        Thumbnail(id: item.id, pixels: 300)
                    }
                }
                .padding(.horizontal, DS.Space.xl)
            }
            PrimaryActionBar { bar }
        }
        .frame(minWidth: 860, idealWidth: 1000, minHeight: 600, idealHeight: 760)
        .onAppear { selection = Set(model.deleteIDs); model.refreshAllowed() }
        .confirmationDialog("Delete \(model.removableIDs.count.formatted()) \(model.removableIDs.count == 1 ? "item" : "items")?", isPresented: $confirming) {
            Button("Delete", role: .destructive) {
                Task {
                    if await model.removeMarked() { audit.rescanPhotos() }
                    selection = Set(model.deleteIDs)
                }
            }
        } message: {
            Text("They go to Recently Deleted in Photos for 30 days. Photos will ask you to confirm.")
        }
    }

    @ViewBuilder private var bar: some View {
        let unselected = model.deleteIDs.filter { !selection.contains($0) }
        switch model.removeState {
        case .removing:
            ProgressView().controlSize(.small)
            Text("Deleting · confirm in Photos’ dialog").font(DS.Font.bodyStrong)
            Spacer()
        case .failed(let message):
            Label("Nothing deleted", systemImage: "exclamationmark.triangle").foregroundStyle(DS.Color.warning).help(message)
            Spacer()
            Button("OK") { model.dismissRemoveResult() }.secondaryAction()
        case .finished(let r) where r.removed.isEmpty:
            Label(r.notRemoved == nil ? "Nothing deleted" : "Nothing deleted: Photos didn’t confirm", systemImage: "info.circle")
                .foregroundStyle(DS.Color.secondaryText).help(r.notRemoved ?? "")
            Spacer()
            Button("OK") { model.dismissRemoveResult() }.secondaryAction()
        default:
            if !unselected.isEmpty {
                Button("Keep \(unselected.count.formatted())") { model.keep(unselected) }.secondaryAction()
                    .help("Changes their mark to Keep")
            } else if model.heldBackCount > 0 {
                Text("\(model.heldBackCount.formatted()) outside the test albums stay for now").foregroundStyle(DS.Color.secondaryText)
            }
            Spacer()
            Button("Done") { dismiss() }.secondaryAction().keyboardShortcut(.cancelAction)
            Button("Delete \(model.removableIDs.count.formatted())…") { confirming = true }
                .destructiveAction()
                .disabled(model.removableIDs.isEmpty || !unselected.isEmpty)
                .help(model.removableIDs.isEmpty ? "Only test copies can be deleted for now" : "Moves them to Recently Deleted")
        }
    }

    struct Item: Identifiable {
        let asset: AssetRecord
        var id: String { asset.localIdentifier }
    }
}

// MARK: - Albums for filing

/// Picks up to 9 albums for the number keys, or makes a new one.
private struct AlbumPinSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: ClutterModel
    @State private var newTitle = ""
    @State private var search = ""

    var body: some View {
        let shown = model.albums.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
        VStack(alignment: .leading, spacing: DS.Space.l) {
            HStack(alignment: .firstTextBaseline) {
                Text("Albums for Filing").font(DS.Font.title)
                Spacer()
                Text("\(model.pinnedAlbums.count) of \(PinnedAlbums.limit)").foregroundStyle(DS.Color.secondaryText).monospacedDigit()
            }
            TextField("Search albums", text: $search).textFieldStyle(.roundedBorder)
            List(shown) { album in
                let pinned = model.isPinned(album.id)
                Toggle(isOn: Binding(get: { pinned }, set: { model.setPinned(album.id, $0) })) {
                    HStack {
                        Text(album.title)
                        Spacer()
                        if let n = model.pinned.ids.firstIndex(of: album.id) {
                            Text("\(n + 1)").font(DS.Font.badge.monospacedDigit())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.2), in: Capsule())
                        }
                        Text(album.count.formatted()).foregroundStyle(DS.Color.secondaryText).monospacedDigit()
                    }
                }
                .disabled(!pinned && !model.canPinMore)
            }
            .listStyle(.bordered)
            HStack {
                TextField("New album", text: $newTitle).textFieldStyle(.roundedBorder)
                    .onSubmit { create() }
                Button("Create") { create() }.secondaryAction()
                    .disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty || !model.canPinMore)
                Spacer()
                Button("Done") { dismiss() }.primaryAction().keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Space.xl)
        .frame(minWidth: 520, idealWidth: 560, minHeight: 520, idealHeight: 600)
        .onAppear { model.refreshAlbums() }
    }

    private func create() {
        let title = newTitle
        newTitle = ""
        Task { await model.createAlbum(title) }
    }
}

/// AVKit's own player with the standard inline controls (play/pause, scrubber, volume, full
/// screen); it plays HDR as Photos does.
struct SystemPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .inline
        v.videoGravity = .resizeAspect
        v.showsFullScreenToggleButton = true
        v.player = player
        return v
    }

    func updateNSView(_ v: AVPlayerView, context: Context) {
        if v.player !== player { v.player = player }
    }
}
