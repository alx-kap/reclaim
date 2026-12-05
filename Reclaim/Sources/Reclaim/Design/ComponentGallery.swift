import SwiftUI

/// Every design component on sample data, for checking the look in light and dark mode.
/// Launch: `open -n -F ~/Library/Caches/Reclaim/build/Reclaim.app --args --gallery`.
/// Uses no library data and changes nothing.
struct ComponentGallery: View {
    enum Page: String, CaseIterable, Identifiable {
        case home = "Home Parts", job = "Job Screen", steps = "Steps & Tags"
        var id: String { rawValue }
    }

    @State private var page: Page? = .home

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { Text($0.rawValue).font(DS.Font.body).tag($0) }
                .navigationSplitViewColumnWidth(min: 200, ideal: 232)
        } detail: {
            switch page ?? .home {
            case .home: GalleryHome()
            case .job: GalleryJob()
            case .steps: GallerySteps()
            }
        }
    }
}

private struct GalleryHome: View {
    @State private var free: Int64 = 213_000_000_000

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    SectionHeader(title: "iCloud") {
                        Text("617 GB of 2 TB used").font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                    }
                    StorageBar(segments: [
                        .init(label: "Photos", bytes: 400_000_000_000, color: DS.Color.photos),
                        .init(label: "Messages", bytes: 217_000_000_000, color: DS.Color.messages),
                    ], capacity: 2_000_000_000_000)
                }
                HeroNumber(value: DS.size(free), label: "You can free up")
                    .onTapGesture { withAnimation { free -= 1_760_000_000 } }
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    SectionHeader("Free Up Space")
                    GroupedRows {
                        JobRow(symbol: "video", tint: DS.Color.photos, title: "Make videos smaller",
                               detail: "1,406 videos · every video stays", amount: "184 GB", isRecommended: true) {}
                        GroupDivider(inset: 84)
                        JobRow(symbol: "message", tint: DS.Color.messages, title: "Remove Messages videos you already have in Photos",
                               detail: "1,078 videos · your texts stay", amount: "29 GB") {}
                    }
                }
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    SectionHeader("Photos breakdown")
                    StorageBar(segments: [
                        .init(label: "Videos", bytes: 342_460_000_000, color: DS.Color.photos),
                        .init(label: "Live Photos", bytes: 57_370_000_000, color: DS.Color.livePhotos),
                        .init(label: "Photos", bytes: 18_750_000_000, color: DS.Color.messages),
                        .init(label: "Other", bytes: 11_450_000_000, color: DS.Color.other),
                    ])
                }
            }
            .padding(.horizontal, DS.Space.page).padding(.vertical, 40)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SampleVideo: Identifiable {
    let id: Int
    let date: String
    let duration: String
    let bytes: Int64
    let favorite: Bool
    let hue: Double
}

private struct GalleryJob: View {
    enum Phase { case review, working, ready, done }
    enum Quality: String, CaseIterable, Identifiable { case smaller = "Smaller", balanced = "Balanced", best = "Best"; var id: String { rawValue } }

    private let videos: [SampleVideo] = [
        ("Aug 2, 2025", "3:12", 1_480), ("Jun 21, 2025", "2:05", 1_120), ("Dec 25, 2024", "4:48", 980),
        ("Apr 3, 2026", "1:37", 860), ("Sep 9, 2024", "2:52", 790), ("Mar 9, 2026", "1:58", 720),
        ("Jul 4, 2023", "3:30", 650), ("Oct 31, 2025", "0:58", 610), ("May 12, 2024", "1:44", 540), ("Jan 1, 2026", "1:12", 480),
    ].enumerated().map { i, v in
        SampleVideo(id: i, date: v.0, duration: v.1, bytes: Int64(v.2) * 1_000_000, favorite: i == 2, hue: Double(i) / 10)
    }

    @State private var selection: Set<Int> = [0, 1, 3, 5, 6, 7, 8, 9]
    @State private var focus: Int? = 0
    @State private var inspector = false
    @State private var quality: Quality = .balanced
    @State private var phase: Phase = .review
    @State private var done = 0

    private var ratio: Double { switch quality { case .smaller: 0.27; case .balanced: 0.36; case .best: 0.6 } }
    private var hero: String { switch quality { case .smaller: "210 GB"; case .balanced: "184 GB"; case .best: "116 GB" } }
    private var selected: [SampleVideo] { videos.filter { selection.contains($0.id) } }
    private var saving: Int64 { selected.map { Int64(Double($0.bytes) * (1 - ratio)) }.reduce(0, +) }

    var body: some View {
        JobScreen(title: "Make Videos Smaller", heroValue: hero, heroLabel: "from 1,406 videos",
                  showsInspector: $inspector) {
            Picker("Quality", selection: $quality.animation()) {
                ForEach(Quality.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).fixedSize().controlSize(.large)
        } content: {
            if phase == .done {
                DoneState(freed: DS.size(saving), detail: "\(selected.count) videos made smaller") {
                    Button("View History") {}.secondaryAction()
                    Button("Done") { phase = .review; done = 0 }.primaryAction()
                }
            } else {
                MediaGrid(items: videos, selection: $selection, focus: $focus, isSelectable: phase == .review) { v, isSelected in
                    MediaTile(title: v.date, subtitle: "Saves \(DS.size(Int64(Double(v.bytes) * (1 - ratio))))",
                              duration: v.duration, isFavorite: v.favorite, isSelected: isSelected, status: status(v)) {
                        Rectangle().fill(Color(hue: v.hue, saturation: 0.25, brightness: 0.72))
                    }
                }
            }
        } inspector: {
            if let v = videos.first(where: { $0.id == focus }) {
                Form {
                    Section(v.date) {
                        LabeledContent("Now", value: DS.size(v.bytes))
                        LabeledContent("After", value: DS.size(Int64(Double(v.bytes) * ratio)))
                        LabeledContent("Video", value: "4K · 60 fps · HDR")
                        LabeledContent("Length", value: v.duration)
                    }
                    Section {
                        Button("Preview 10 Seconds") {}
                        Button("Compare Side by Side…") {}
                    }
                }
                .formStyle(.grouped)
            }
        } actions: {
            switch phase {
            case .review:
                Text("\(selected.count) selected · saves **\(DS.size(saving))**").foregroundStyle(DS.Color.secondaryText)
                Spacer()
                Button("Shrink \(selected.count) Videos") { run() }.primaryAction().disabled(selected.isEmpty)
            case .working:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Shrinking \(min(done + 1, selected.count)) of \(selected.count)")
                    ProgressView(value: Double(done), total: Double(max(selected.count, 1)))
                }
                Button("Pause") {}.secondaryAction()
            case .ready:
                Text("\(selected.count) smaller copies are ready").font(DS.Font.bodyStrong)
                Spacer()
                Button("Compare…") {}.secondaryAction()
                Button("Remove \(selected.count) Originals") { phase = .done }.destructiveAction()
            case .done:
                Spacer()
            }
        }
    }

    private func status(_ v: SampleVideo) -> MediaTileStatus {
        guard phase != .review, let k = selected.firstIndex(where: { $0.id == v.id }) else { return .idle }
        if k < done || phase == .ready { return .done("Ready") }
        return k == done ? .working("Shrinking…") : .idle
    }

    private func run() {
        phase = .working; done = 0
        Task { @MainActor in
            while done < selected.count {
                try? await Task.sleep(for: .milliseconds(400))
                withAnimation { done += 1 }
            }
            phase = .ready
        }
    }
}

private struct GallerySteps: View {
    @State private var opened = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                GroupedRows {
                    StepRow(number: 1, title: "Open the Messages list in Storage settings", isDone: opened, isCurrent: !opened) {
                        Button("Open Settings") { opened = true }.primaryAction()
                    }
                    GroupDivider()
                    StepRow(number: 2, title: "Delete the videos marked In Photos", isCurrent: opened) {
                        Button("Show Me") {}.secondaryAction()
                    }
                    GroupDivider()
                    StepRow(number: 3, title: "Check iCloud again in a few days") {
                        Button("Add Reading…") {}.secondaryAction()
                    }
                }
                HStack(spacing: DS.Space.m) {
                    StatusTag(text: "In Photos", kind: .info)
                    StatusTag(text: "Keep")
                    StatusTag(text: "Waiting for iCloud", kind: .pending)
                    StatusTag(text: "Freed", kind: .done)
                }
                HStack(spacing: DS.Space.m) {
                    Button("Continue") {}.primaryAction()
                    Button("Cancel") {}.secondaryAction()
                    Button("Remove Originals") {}.destructiveAction()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sizes").font(DS.Font.headline)
                    Text([184_000_000_000, 18_370_000_000, 1_760_000_000, 620_000_000, 1_380_000_000_000]
                        .map { DS.size(Int64($0)) }.joined(separator: " · "))
                        .font(DS.Font.body).monospacedDigit()
                }
            }
            .padding(.horizontal, DS.Space.page).padding(.vertical, 40)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
