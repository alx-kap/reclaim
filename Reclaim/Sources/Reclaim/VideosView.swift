import AVKit
import SwiftUI
import ReclaimCore

/// Shrink Videos: pick videos and a quality, re-encode them into new items, review, then
/// remove the originals. Nothing is removed without the review step and Apple's confirmation.
struct VideosView: View {
    @Bindable var model: VideosModel
    @State private var selection: String?
    @State private var showExcluded = false
    @State private var confirmRemove = false

    var body: some View {
        DetailColumn(isPresented: selected != nil, close: { selection = nil }) {
            main
        } detail: {
            if let selected { VideoDetail(model: model, video: selected) }
        }
        .onAppear { model.refresh() }
        .confirmationDialog("Remove \(model.readyCount) original\(model.readyCount == 1 ? "" : "s")?",
                            isPresented: $confirmRemove) {
            Button("Move Originals to Recently Deleted") { model.removeOriginals() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each original has a smaller replacement that was checked against it: same date, location, favorite and albums. The originals go to Recently Deleted, where you can restore them for 30 days. Photos will ask you to confirm.")
        }
    }

    private var selected: VideoCandidate? { model.candidates.first { $0.id == selection } }

    // MARK: Main column

    private var main: some View {
        VStack(spacing: 0) {
            header
            if let error = model.loadError {
                ContentUnavailableView("Couldn't read your videos", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if model.isLoading {
                ProgressView("Looking for videos…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.candidates.isEmpty {
                ContentUnavailableView("No videos to shrink", systemImage: "film.stack",
                                       description: Text("Add videos to an album named “\(TestSetGuard.trialAlbumTitle)” in Photos."))
            } else {
                list
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .animation(.snappy, value: model.readyCount)
        .animation(.snappy, value: model.isRunning)
        .animation(.snappy, value: model.summary)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Shrink Videos").font(.largeTitle.bold())
                    Text("Reclaim makes a smaller copy of each video, checks it, and only then offers to remove the original.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Label("Test and trial albums only", systemImage: "lock.shield")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.orange.opacity(0.15), in: Capsule())
                    .foregroundStyle(.orange)
                    .help("Reclaim only changes test copies in “\(TestSetGuard.albumTitle)” and up to \(TestSetGuard.trialLimit) videos you put in “\(TestSetGuard.trialAlbumTitle)”.")
            }
            HStack(spacing: 12) {
                Metric(label: "Selected", value: "\(model.selectedAll.count)", detail: "of \(model.eligible.count) videos")
                Metric(label: "Now", value: bytes(model.selectedBytes))
                Metric(label: "After", value: "~" + bytes(model.selectedEstimate))
                Metric(label: "You save", value: "~" + bytes(max(0, model.selectedBytes - model.selectedEstimate)), tint: .green)
                if model.totalSaved > 0 {
                    Metric(label: "Saved so far", value: bytes(model.totalSaved), tint: .green)
                }
            }
            HStack(spacing: 12) {
                Text("Quality").font(.headline)
                Picker("Quality", selection: $model.defaultPreset) {
                    ForEach(ReencodeProfile.Preset.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
                Text(presetHint(model.defaultPreset))
                    .font(.callout).foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.2), value: model.defaultPreset)
            }
        }
        .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 12)
    }

    private var list: some View {
        List(selection: $selection) {
            Section {
                ForEach(model.eligible) { v in
                    VideoRow(model: model, video: v).tag(v.id)
                }
                if model.hiddenByFilters > 0 {
                    HStack {
                        Text("\(model.hiddenByFilters) more hidden by filters").foregroundStyle(.secondary)
                        Button("Show All") { model.clearFilters() }.buttonStyle(.link)
                    }
                    .font(.callout)
                }
            } header: {
                SectionTitle(text: "Videos", detail: "\(model.eligible.count) · \(bytes(model.eligible.reduce(0) { $0 + $1.bytes }))") {
                    FilterMenu(model: model)
                    Picker("Sort", selection: $model.sortOrder) {
                        ForEach(VideosModel.SortOrder.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu).labelsHidden().fixedSize()
                    let all = Set(model.eligible.filter { model.status(of: $0.id).isStartable }.map(\.id))
                    Button(model.checked.isSuperset(of: all) && !all.isEmpty ? "Deselect All" : "Select All") {
                        model.checked = model.checked.isSuperset(of: all) ? model.checked.subtracting(all) : model.checked.union(all)
                    }
                    .buttonStyle(.link).font(.callout)
                    .disabled(all.isEmpty)
                }
            }
            if !model.finished.isEmpty {
                Section {
                    ForEach(model.finished) { v in VideoRow(model: model, video: v, savedOverride: model.shrunk[v.id]).tag(v.id) }
                } header: {
                    SectionTitle(text: "Shrunk", detail: "\(model.finished.count) · saved \(bytes(model.totalSaved))")
                }
            }
            if !model.excluded.isEmpty {
                Section(isExpanded: $showExcluded) {
                    ForEach(model.excluded) { v in VideoRow(model: model, video: v).tag(v.id) }
                } header: {
                    SectionTitle(text: "Not included", detail: "\(model.excluded.count) · \(bytes(model.excluded.reduce(0) { $0 + $1.bytes }))")
                }
            }
        }
        .listStyle(.inset)
        .animation(.snappy, value: model.finished.map(\.id))
        .animation(.snappy, value: model.eligible.map(\.id))
    }

    // MARK: Action bar

    private var actionBar: some View {
        VStack(spacing: 0) {
            if model.readyCount > 0 && !model.isRunning {
                ReadyBanner(count: model.readyCount, saving: model.readySavings, isRemoving: model.isRemoving) {
                    confirmRemove = true
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            Divider()
            HStack(spacing: 12) {
                if let error = model.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).lineLimit(2).font(.callout)
                } else if model.isRunning {
                    ProgressView().controlSize(.small)
                    Text("Working on \(model.pendingCount) video\(model.pendingCount == 1 ? "" : "s"). Your originals aren't touched.")
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                } else if let summary = model.summary {
                    SummaryLine(summary: summary) { model.summary = nil }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                Spacer()
                if model.isRunning {
                    Button { model.pause() } label: { Label("Pause", systemImage: "pause.fill") }
                        .controlSize(.large)
                        .help("Stop after the current step. Resume continues where it left off.")
                } else {
                    let n = model.selectedIdle.count
                    Button {
                        model.start()
                    } label: {
                        Label(n > 0 ? "Shrink \(n) Video\(n == 1 ? "" : "s")" : (model.canResume ? "Resume" : "Shrink Videos"),
                              systemImage: model.canResume && n == 0 ? "play.fill" : "wand.and.rays")
                            .contentTransition(.numericText())
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(n == 0 && !model.canResume)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(.bar)
    }

    private func presetHint(_ p: ReencodeProfile.Preset) -> String {
        switch p {
        case .small: "Smallest files. Fine detail can soften in busy scenes."
        case .balanced: "About half the size or less. Differences are hard to spot."
        case .high: "Closest to the original; saves less space."
        }
    }
}

// MARK: - Filters and summary

struct FilterMenu: View {
    @Bindable var model: VideosModel

    var body: some View {
        Menu {
            Picker("Resolution", selection: $model.resolutionFilter) {
                Text("All Resolutions").tag(ReencodeProfile.Resolution?.none)
                Text("4K").tag(ReencodeProfile.Resolution?.some(.uhd4K))
                Text("1080p").tag(ReencodeProfile.Resolution?.some(.hd1080))
            }
            Picker("Age", selection: $model.ageFilter) {
                ForEach(VideosModel.AgeFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            Picker("Size", selection: $model.sizeFilter) {
                ForEach(VideosModel.SizeFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            if model.isFiltered {
                Divider()
                Button("Clear Filters") { model.clearFilters() }
            }
        } label: {
            Label("Filter", systemImage: model.isFiltered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help("Filter by resolution, age or size")
    }
}

struct SummaryLine: View {
    let summary: VideosModel.Summary
    let dismiss: () -> Void
    @State private var showDetails = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: summary.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(summary.failed.isEmpty ? .green : .orange)
            Text(text).lineLimit(1)
            if !summary.skipped.isEmpty || !summary.failed.isEmpty {
                Button("Details") { showDetails = true }
                    .buttonStyle(.link)
                    .popover(isPresented: $showDetails, arrowEdge: .top) { details }
            }
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Dismiss")
        }
        .font(.callout)
    }

    private var text: String {
        var parts: [String] = []
        switch summary.kind {
        case .run:
            if summary.ready > 0 { parts.append("\(summary.ready) ready (\(bytes(summary.saved)))") }
        case .removal:
            parts.append("\(summary.removed) original\(summary.removed == 1 ? "" : "s") removed, \(bytes(summary.saved)) saved")
        }
        if !summary.skipped.isEmpty { parts.append("\(summary.skipped.count) skipped") }
        if !summary.failed.isEmpty { parts.append("\(summary.failed.count) didn’t work") }
        return parts.isEmpty ? "Nothing to do" : parts.joined(separator: " · ")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(summary.failed) { line in
                Label { VStack(alignment: .leading) { Text(line.name); Text(line.reason).font(.caption).foregroundStyle(.secondary) } }
                    icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            ForEach(summary.skipped) { line in
                Label { VStack(alignment: .leading) { Text(line.name); Text(line.reason).font(.caption).foregroundStyle(.secondary) } }
                    icon: { Image(systemName: "forward.fill").foregroundStyle(.secondary) }
            }
        }
        .padding(14)
        .frame(width: 360, alignment: .leading)
    }
}

// MARK: - Row

struct VideoRow: View {
    let model: VideosModel
    let video: VideoCandidate
    var savedOverride: Int64?

    var body: some View {
        let status = model.status(of: video.id)
        HStack(spacing: 12) {
            if video.excludedBecause == nil && savedOverride == nil {
                Toggle("Include", isOn: Binding(
                    get: { model.checked.contains(video.id) },
                    set: { on in if on { model.checked.insert(video.id) } else { model.checked.remove(video.id) } }))
                    .toggleStyle(.checkbox).labelsHidden()
                    .disabled(!status.isStartable)
            }
            Thumbnail(id: video.id, duration: video.duration)
                .frame(width: 80, height: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(video.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? video.filename)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Tag(text: video.resolution.rawValue)
                    if video.isFavorite { Image(systemName: "heart.fill").foregroundStyle(.pink).help("Favorite — stays a favorite") }
                    if video.albumCount > 0 { Label("\(video.albumCount)", systemImage: "rectangle.stack").help("In \(video.albumCount) album(s) — stays in them") }
                    if video.hasLocation { Image(systemName: "location.fill").help("Has a location — kept") }
                    if let why = video.excludedBecause, savedOverride == nil { Text(why) }
                }
                .font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
            }
            Spacer(minLength: 12)
            sizes(status)
            if video.excludedBecause == nil && savedOverride == nil {
                PresetMenu(model: model, id: video.id).disabled(!status.isStartable)
            }
            StatusBadge(status: savedOverride.map { .done(saved: $0) } ?? status)
                .frame(width: 150, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .opacity(video.excludedBecause != nil && savedOverride == nil ? 0.6 : 1)
        .animation(.snappy, value: status)
    }

    @ViewBuilder
    private func sizes(_ status: VideosModel.Status) -> some View {
        HStack(spacing: 6) {
            Text(bytes(video.bytes))
            if let saved = savedOverride {
                Text("was \(bytes(video.bytes + saved))").foregroundStyle(.tertiary)
            } else if video.excludedBecause == nil, let est = model.after(video) {
                let measured = model.isMeasured(video)
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                Text((measured ? "" : "~") + bytes(est))
                    .foregroundStyle(measured ? Color.green : Color.secondary)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: est)
                    .help(measured ? "Measured size of the new copy" : "Estimate; Preview Quality measures it")
            }
        }
        .font(.callout.monospacedDigit())
    }
}

struct PresetMenu: View {
    let model: VideosModel
    let id: String

    var body: some View {
        Menu {
            Picker("Quality", selection: Binding(
                get: { model.overrides[id] },
                set: { model.overrides[id] = $0 })) {
                Text("Default (\(model.defaultPreset.title))").tag(ReencodeProfile.Preset?.none)
                Divider()
                ForEach(ReencodeProfile.Preset.allCases) { Text($0.title).tag(ReencodeProfile.Preset?.some($0)) }
            }
            .pickerStyle(.inline)
        } label: {
            Text(model.preset(for: id).title)
                .foregroundStyle(model.overrides[id] == nil ? .secondary : .primary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Quality for this video")
    }
}

/// What's happening to one video, with motion that follows the work.
struct StatusBadge: View {
    let status: VideosModel.Status

    var body: some View {
        Group {
            switch status {
            case .idle:
                EmptyView()
            case .waiting:
                Label("Waiting", systemImage: "clock").foregroundStyle(.secondary)
            case .working(let phase, let fraction):
                HStack(spacing: 6) {
                    Text(phaseTitle(phase)).foregroundStyle(.secondary)
                    ProgressRing(fraction: fraction).frame(width: 16, height: 16)
                }
            case .ready(let saved):
                Label("Ready", systemImage: "checkmark.circle.fill")
                    .help("New copy made and checked; saves \(bytes(saved)) once the original is removed")
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, value: saved)
            case .removing:
                HStack(spacing: 6) { Text("Removing original").foregroundStyle(.secondary); ProgressView().controlSize(.small) }
            case .undoing:
                HStack(spacing: 6) { Text("Undoing").foregroundStyle(.secondary); ProgressView().controlSize(.small) }
            case .done(let saved):
                Label("Saved \(bytes(saved))", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            case .skipped(let why):
                Label("Skipped", systemImage: "forward.fill").foregroundStyle(.secondary).help(why)
            case .failed(let why):
                Label("Didn't work", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(why)
            }
        }
        .font(.callout)
        .lineLimit(1)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}

func phaseTitle(_ p: ReplaceEngine.Progress.Phase) -> String {
    switch p {
    case .downloading: "Downloading"
    case .encoding: "Re-encoding"
    case .checkingFile: "Checking"
    case .adding: "Adding to Photos"
    case .checkingItem: "Verifying"
    case .finished: "Done"
    }
}

/// Determinate ring when `fraction` is known, a spinning arc otherwise.
struct ProgressRing: View {
    let fraction: Double?
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 2.5)
            if let fraction {
                Circle().trim(from: 0, to: max(0.02, fraction))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: fraction)
            } else {
                Circle().trim(from: 0, to: 0.3)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: spin)
                    .onAppear { spin = true }
            }
        }
    }
}

struct ReadyBanner: View {
    let count: Int
    let saving: Int64
    let isRemoving: Bool
    let review: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
                .symbolEffect(.bounce, value: count)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(count) smaller cop\(count == 1 ? "y is" : "ies are") ready and checked")
                    .font(.headline).contentTransition(.numericText())
                Text("Remove the originals to free \(bytes(saving)) in iCloud. Until then both versions are in your library.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(isRemoving ? "Removing…" : "Remove Originals…", action: review)
                .controlSize(.large)
                .disabled(isRemoving)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.green.opacity(0.08))
    }
}

// MARK: - Small pieces

struct Metric: View {
    let label: String
    let value: String
    var detail: String?
    var tint: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold().monospacedDigit()).foregroundStyle(tint)
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(minWidth: 120, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }
}

struct Tag: View {
    let text: String
    var body: some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.5)))
    }
}

struct SectionTitle<Accessory: View>: View {
    let text: String
    let detail: String
    @ViewBuilder var accessory: Accessory

    init(text: String, detail: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.text = text; self.detail = detail; self.accessory = accessory()
    }

    var body: some View {
        HStack {
            Text(text).font(.headline)
            Text(detail).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            accessory
        }
    }
}

struct Thumbnail: View {
    let id: String
    var duration: Double?
    var pixels: CGFloat = 200
    @State private var image: CGImage?

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottomTrailing) {
                if let duration {
                    Text(ReclaimFormat.duration(duration))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(.white).padding(3)
                }
            }
            .animation(.easeOut(duration: 0.25), value: image != nil)
            .task(id: id) { image = await PhotoLibraryAccess.thumbnail(localIdentifier: id, pixels: pixels) }
    }
}

enum ReclaimFormat {
    static func duration(_ s: Double) -> String { Reclaim.duration(s) }
}
