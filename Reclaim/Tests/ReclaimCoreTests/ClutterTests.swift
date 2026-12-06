import Foundation
import Testing
@testable import ReclaimCore

@Suite struct ClutterTests {
    static func asset(_ id: String, _ kind: AssetRecord.MediaKind = .image, subtypes: AssetSubtypes = [],
                      date: String = "2026-03-10T12:00:00Z", bytes: Int64 = 1_000_000,
                      favorite: Bool = false, hidden: Bool = false, source: AssetRecord.Source = .userLibrary) -> AssetRecord {
        AssetRecord(localIdentifier: id, mediaKind: kind, subtypes: subtypes, source: source, isFavorite: favorite, isHidden: hidden,
                    creationDate: ISO8601DateFormatter().date(from: date),
                    resources: [ResourceRecord(kind: kind == .video ? .video : .photo, uti: "x", filename: id, bytes: bytes, isLocal: true)])
    }

    static let sharp = ClutterFeatures(aesthetics: 0.3, isUtility: false, sharpness: 900, brightness: 0.5)

    @Test func metadataCategories() {
        #expect(ClutterSorter.category(of: Self.asset("s", subtypes: .screenshot), features: nil) == .screenshots)
        #expect(ClutterSorter.category(of: Self.asset("r", .video, subtypes: .screenRecording), features: nil) == .screenRecordings)
        #expect(ClutterSorter.category(of: Self.asset("v", .video, bytes: 600_000_000), features: nil) == .largeVideos)
        #expect(ClutterSorter.category(of: Self.asset("v2", .video, bytes: 100_000_000), features: nil) == nil)
        // A photo without measurements is in no Vision category.
        #expect(ClutterSorter.category(of: Self.asset("p"), features: nil) == nil)
    }

    @Test func neverClutter() {
        for a in [Self.asset("f", subtypes: .screenshot, favorite: true), Self.asset("h", subtypes: .screenshot, hidden: true),
                  Self.asset("x", subtypes: .screenshot, source: .sharedAlbum)] {
            #expect(ClutterSorter.category(of: a, features: nil) == nil)
            #expect(!ClutterSorter.needsAnalysis(a))
        }
        #expect(!ClutterSorter.needsAnalysis(Self.asset("s", subtypes: .screenshot)))
        #expect(ClutterSorter.needsAnalysis(Self.asset("p")))
    }

    @Test func visionCategories() {
        let doc = ClutterFeatures(aesthetics: -0.1, isUtility: true, sharpness: 900, brightness: 0.8)
        let soft = ClutterFeatures(aesthetics: -0.5, isUtility: false, sharpness: 20, brightness: 0.4)
        let softButNice = ClutterFeatures(aesthetics: 0.2, isUtility: false, sharpness: 20, brightness: 0.4)
        let pocket = ClutterFeatures(aesthetics: -0.4, isUtility: false, sharpness: 600, brightness: 0.01)
        let night = ClutterFeatures(aesthetics: -0.4, isUtility: false, sharpness: 600, brightness: 0.03)
        #expect(ClutterSorter.category(of: Self.asset("a"), features: doc) == .documents)
        #expect(ClutterSorter.category(of: Self.asset("b"), features: soft) == .blurry)
        #expect(ClutterSorter.category(of: Self.asset("c"), features: softButNice) == nil)
        #expect(ClutterSorter.category(of: Self.asset("d"), features: pocket) == .blurry)
        #expect(ClutterSorter.category(of: Self.asset("e"), features: Self.sharp) == nil)
        #expect(ClutterSorter.category(of: Self.asset("n"), features: night) == nil)
    }

    @Test func sortOrders() {
        let xs = [Self.asset("old", subtypes: .screenshot, date: "2020-01-01T00:00:00Z"),
                  Self.asset("new", subtypes: .screenshot, date: "2025-01-01T00:00:00Z"),
                  Self.asset("big", .video, bytes: 2_000_000_000), Self.asset("bigger", .video, bytes: 3_000_000_000)]
        let c = ClutterSorter.sort(xs, features: [:])
        #expect(c[.screenshots]?.map(\.localIdentifier) == ["new", "old"])
        #expect(c[.largeVideos]?.map(\.localIdentifier) == ["bigger", "big"])
    }

    @Test func monthAndOnThisDayDecks() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let xs = [Self.asset("a", date: "2024-12-05T10:00:00Z"), Self.asset("b", date: "2024-12-20T10:00:00Z"),
                  Self.asset("c", date: "2026-12-05T08:00:00Z"), Self.asset("d", date: "2019-12-05T08:00:00Z"),
                  Self.asset("h", date: "2024-12-06T10:00:00Z", hidden: true), Self.asset("f", date: "2024-12-07T10:00:00Z", favorite: true)]
        let today = ISO8601DateFormatter().date(from: "2026-12-05T12:00:00Z")!
        #expect(TriageDeck.month(2024, 12).items(assets: xs, categories: [:], calendar: cal).map(\.localIdentifier) == ["a", "f", "b"])
        #expect(TriageDeck.onThisDay.items(assets: xs, categories: [:], today: today, calendar: cal).map(\.localIdentifier) == ["d", "a"])
        let months = TriageDeck.months(xs, calendar: cal)
        #expect(months.map(\.deck) == [.month(2026, 12), .month(2024, 12), .month(2019, 12)])
        #expect(months.map(\.ids) == [["c"], ["a", "f", "b"], ["d"]])
    }

    @Test func marksQueueAndUndo() {
        var s = TriageState()
        let deck = ["1", "2", "3", "4"]
        s.mark("1", .delete)
        s.mark("2", .later)
        s.mark("3", .keep)
        #expect(s.queue(deck) == ["4", "2"])
        #expect(s.ids(marked: .delete) == ["1"])
        #expect(s.undo() == "3")
        #expect(s.queue(deck) == ["3", "4", "2"])
        s.mark("2", .delete)
        #expect(s.undo() == "2")
        #expect(s.mark(of: "2") == .later)
        s.forget(["1"])
        #expect(s.mark(of: "1") == nil)
        #expect(s.undo() == "2")
        #expect(!s.canUndo)
    }

    @Test func statePersists() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "triage-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var s = TriageState()
        s.mark("x", .delete)
        try s.save(to: url)
        let back = TriageState.load(from: url)
        #expect(back.mark(of: "x") == .delete)
        #expect(back.canUndo)
    }
}

@Suite struct PinnedAlbumsTests {
    @Test func pinsUpToNineInKeyOrder() {
        var p = PinnedAlbums()
        for i in 1...10 { _ = p.pin("a\(i)") }
        #expect(p.ids.count == 9)
        let again = p.pin("a1")
        #expect(!again)
        #expect(p.album(forKey: 1) == "a1")
        #expect(p.album(forKey: 9) == "a9")
        #expect(p.album(forKey: 0) == nil)
        p.unpin("a2")
        #expect(p.album(forKey: 2) == "a3")
        p.keep(only: ["a3", "a5"])
        #expect(p.ids == ["a3", "a5"])
        #expect(p.album(forKey: 3) == nil)
    }

    @Test func emptyHasNoKeys() {
        #expect(PinnedAlbums().album(forKey: 1) == nil)
    }

    @Test func scaffoldingAlbumsAreNeverOffered() {
        #expect(!PhotoAlbums.isOffered(title: "Reclaim Trial"))
        #expect(!PhotoAlbums.isOffered(title: "Reclaim Test"))
        #expect(PhotoAlbums.isOffered(title: "Reclaim Test B"))
        #expect(PhotoAlbums.isOffered(title: "Family"))
    }

    @Test func persists() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pins-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var p = PinnedAlbums(); p.pin("x"); p.pin("y")
        try p.save(to: url)
        #expect(PinnedAlbums.load(from: url).ids == ["x", "y"])
    }
}
