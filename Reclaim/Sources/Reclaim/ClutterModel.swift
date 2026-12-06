import Foundation
import Observation
import ReclaimCore

/// State of the Clutter screen (M5): the categories, the decks to go through, and the person's
/// Keep / Delete / Later marks. Marking deletes nothing; Delete is a separate, confirmed batch.
@MainActor @Observable
final class ClutterModel {
    enum LoadState: Equatable {
        case idle
        case working(String, Double?)
        case ready
        case failed(String)
    }

    private(set) var state: LoadState = .idle
    private(set) var categories: [ClutterCategory: [AssetRecord]] = [:]
    private(set) var assets: [String: AssetRecord] = [:]
    private(set) var library: [AssetRecord] = []
    private(set) var triage = TriageState.load()
    /// Months with items, newest first (indexed once per load: a month deck is a lookup).
    private(set) var months: [(deck: TriageDeck, ids: [String])] = []
    private var task: Task<Void, Never>?
    private var loadedFrom: Date?

    // MARK: Loading

    func load(from photos: AuditIndexer.PhotosData?) {
        guard let photos, !photos.assets.isEmpty, task == nil else { return }
        if state == .ready, loadedFrom == photos.scannedAt { return }
        let raw = photos.assets, scannedAt = photos.scannedAt
        if categories.isEmpty { state = .working("Looking through your library…", nil) }
        task = Task {
            let result = await Task.detached(priority: .utility) { () -> Result<([AssetRecord], ClutterFinder.Result), Error> in
                do {
                    let assets = SimilarityFinder.discountingScaffolding(raw)
                    let found = try await ClutterFinder(store: try SimilarityStore()).run(assets: assets) { p in
                        Task { @MainActor in self.progress(p) }
                    }
                    return .success((assets, found))
                } catch { return .failure(error) }
            }.value
            switch result {
            case .success(let (assets, found)):
                library = assets
                self.assets = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
                categories = found.categories
                months = TriageDeck.months(assets)
                state = .ready
                loadedFrom = scannedAt
                // Marks on items that are gone from the library are dropped.
                let gone = Set(triage.marks.keys).subtracting(self.assets.keys)
                if !gone.isEmpty { triage.forget(gone); save() }
            case .failure(let error):
                if categories.isEmpty { state = .failed(error.localizedDescription) }
            }
            task = nil
        }
    }

    private func progress(_ p: ClutterFinder.Progress) {
        guard categories.isEmpty, p.total > 0 else { return }
        state = .working("Looking at photos… \(p.done.formatted()) of \(p.total.formatted())", Double(p.done) / Double(p.total))
    }

    // MARK: Decks

    var deck: TriageDeck?
    /// The item on screen in the open deck.
    var current: String? { didSet { if current != oldValue { refreshCurrentAlbums() } } }

    func ids(_ deck: TriageDeck) -> [String] {
        switch deck {
        case .category(let c): (categories[c] ?? []).map(\.localIdentifier)
        case .month: months.first { $0.deck == deck }?.ids ?? []
        case .onThisDay: deck.items(assets: library, categories: categories).map(\.localIdentifier)
        }
    }
    func items(_ deck: TriageDeck) -> [AssetRecord] { ids(deck).compactMap { assets[$0] } }
    func queue(_ deck: TriageDeck) -> [String] { triage.queue(ids(deck)) }
    func bytes(_ deck: TriageDeck) -> Int64 { items(deck).reduce(0) { $0 + $1.knownBytes } }

    func open(_ deck: TriageDeck) {
        self.deck = deck
        current = queue(deck).first
    }

    func close() { deck = nil; current = nil }

    /// Marks the item on screen and moves on to the next one still to decide.
    func mark(_ mark: TriageMark) {
        guard let deck, let id = current else { return }
        let before = queue(deck)
        triage.mark(id, mark)
        save()
        let after = queue(deck)
        let rest = before.firstIndex(of: id).map { Array(before[($0 + 1)...]) } ?? []
        current = rest.first { after.contains($0) && $0 != id } ?? after.first { $0 != id } ?? (after.contains(id) ? id : nil)
    }

    /// Takes back the last mark and shows that item again.
    func undo() {
        guard let id = triage.undo() else { return }
        save()
        current = id
    }

    var canUndo: Bool { triage.canUndo }

    // MARK: Marked for deletion

    var deleteIDs: [String] { triage.ids(marked: .delete).filter { assets[$0] != nil } }
    var deleteBytes: Int64 { deleteIDs.reduce(0) { $0 + (assets[$1]?.knownBytes ?? 0) } }

    /// Changes a Delete mark to Keep (from the review list).
    func keep(_ ids: some Sequence<String>) {
        for id in ids { triage.mark(id, .keep) }
        save()
    }

    private func save() { try? triage.save() }

    // MARK: Deleting

    enum RemoveState: Equatable {
        case idle, removing
        case finished(TriageRemover.Result)
        case failed(String)
    }

    private(set) var removeState: RemoveState = .idle
    /// Items the test-set guard lets Reclaim change (deletion is limited to test copies for now).
    private(set) var allowed: Set<String> = []
    /// Reclaim's registered test copies (tagged on screen).
    private(set) var testCopies: Set<String> = []
    private(set) var history: [ReplaceHistory.Day] = []
    var totalFreed: Int64 { history.reduce(0) { $0 + $1.savedBytes } }

    var removableIDs: [String] { deleteIDs.filter(allowed.contains) }
    var removableBytes: Int64 { removableIDs.reduce(0) { $0 + (assets[$1]?.knownBytes ?? 0) } }
    var heldBackCount: Int { deleteIDs.count - removableIDs.count }

    func refreshAllowed() {
        let ids = deleteIDs
        Task.detached(priority: .utility) {
            let ok = TestSetGuard.allowed(ids)
            let copies = Set(((try? TestSetRegistry().load()) ?? []).map(\.localIdentifier))
            let days = (try? TriageRemover().journal.items().filter { $0.preset == TriageRemover.preset }).map { ReplaceHistory.days($0) } ?? []
            await MainActor.run { self.allowed = ok; self.history = days; self.testCopies = copies }
        }
    }

    /// Deletes every removable item marked Delete (Reclaim's confirmation comes first, in the
    /// view; Photos asks again). Returns true when something was deleted.
    @discardableResult
    func removeMarked() async -> Bool {
        guard removeState != .removing else { return false }
        let ids = removableIDs
        let bytes = Dictionary(ids.map { ($0, assets[$0]?.knownBytes ?? 0) }, uniquingKeysWith: { a, _ in a })
        removeState = .removing
        let outcome = await Task.detached { () -> Result<TriageRemover.Result, Error> in
            do { return .success(try await TriageRemover().remove(ids, bytes: bytes)) } catch { return .failure(error) }
        }.value
        switch outcome {
        case .success(let r):
            removeState = .finished(r)
            let gone = Set(r.removed)
            triage.forget(gone)
            save()
            library.removeAll { gone.contains($0.localIdentifier) }
            for id in gone { assets[id] = nil }
            for (c, xs) in categories { categories[c] = xs.filter { !gone.contains($0.localIdentifier) } }
            months = TriageDeck.months(library)
            refreshAllowed()
            return !gone.isEmpty
        case .failure(let e):
            removeState = .failed("\(e)")
            return false
        }
    }

    func dismissRemoveResult() { removeState = .idle }

    // MARK: Filing into albums (M5 step 3)

    private(set) var pinned = PinnedAlbums.load()
    /// The person's albums (Reclaim's own left out).
    private(set) var albums: [PhotoAlbums.Album] = []
    /// Pinned albums the item on screen is in.
    private(set) var currentAlbums: Set<String> = []
    private(set) var filingError: String?

    var pinnedAlbums: [PhotoAlbums.Album] { pinned.ids.compactMap { id in albums.first { $0.id == id } } }

    func refreshAlbums() {
        albums = PhotoAlbums.userAlbums()
        let before = pinned
        pinned.keep(only: Set(albums.map(\.id)))
        if pinned != before { savePins() }
        refreshCurrentAlbums()
    }

    private func refreshCurrentAlbums() {
        guard let id = current, !pinned.ids.isEmpty else { currentAlbums = []; return }
        currentAlbums = PhotoAlbums.albums(containing: id, among: Set(pinned.ids))
    }

    /// Number key `n`: puts the item on screen into that pinned album, or takes it out again.
    func toggleAlbum(key n: Int) {
        guard let id = current, let album = pinned.album(forKey: n) else { return }
        let want = !currentAlbums.contains(album)
        Task {
            do {
                let isIn = try await PhotoAlbums.set(id, in: album, to: want)
                filingError = nil
                guard current == id else { return }
                if isIn { currentAlbums.insert(album) } else { currentAlbums.remove(album) }
            } catch {
                filingError = "\(error)"
            }
        }
    }

    func isPinned(_ albumID: String) -> Bool { pinned.ids.contains(albumID) }
    var canPinMore: Bool { pinned.ids.count < PinnedAlbums.limit }

    func setPinned(_ albumID: String, _ on: Bool) {
        if on { pinned.pin(albumID) } else { pinned.unpin(albumID) }
        savePins()
        refreshCurrentAlbums()
    }

    func createAlbum(_ title: String) async {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        do {
            let id = try await PhotoAlbums.create(title: title)
            refreshAlbums()
            setPinned(id, true)
        } catch {
            filingError = "\(error)"
        }
    }

    private func savePins() { try? pinned.save() }
}
