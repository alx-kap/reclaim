import AVKit
import SwiftUI
import ReclaimCore

/// Make Videos Smaller: pick videos and a quality, re-encode them into new items, review, then
/// remove the originals. Nothing is removed without the review step and Apple's confirmation.
/// Built on `JobScreen` (docs/UI-OVERHAUL.md §5).
struct VideosView: View {
    @Bindable var model: VideosModel
    @State private var focus: String?
    @State private var showsInspector = false
    @State private var showExcluded = false
    @State private var confirmRemove = false
    @State private var showsQueue = false

    var body: some View {
        JobScreen(title: "Make Videos Smaller", heroValue: hero.value, heroLabel: hero.label, heroTint: hero.tint,
                  showsInspector: $showsInspector) {
            controls
        } content: {
            content
        } inspector: {
            if let video = model.candidates.first(where: { $0.id == focus }) {
                VideoDetail(model: model, video: video)
            } else {
                ContentUnavailableView("No Video Selected", systemImage: "video")
            }
        } actions: {
            actions
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                FilterMenu(model: model)
                Picker("Sort", selection: $model.sortOrder) {
                    ForEach(VideosModel.SortOrder.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu).fixedSize()
                .padding(.horizontal, 6)
                .help("Sort")
            }
        }
        .onAppear {
            model.refresh()
            if let id = model.pendingFocus {
                if model.excluded.contains(where: { $0.id == id }) { showExcluded = true }
                focus = id
                model.pendingFocus = nil
            }
        }
        // Clicking a video opens its panel (quality, 10-second preview, steps), as on Photos.
        .onChange(of: focus) { if focus != nil { showsInspector = true } }
        .animation(.snappy, value: model.readyCount)
        .animation(.snappy, value: model.isRunning)
        .onChange(of: model.queue.isEmpty) { if model.queue.isEmpty { showsQueue = false } }
        .animation(.snappy, value: model.summary)
        .confirmationDialog("Remove \(model.readyCount) original\(model.readyCount == 1 ? "" : "s")?",
                            isPresented: $confirmRemove) {
            Button("Remove Originals", role: .destructive) { model.removeOriginals() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The smaller copies stay in your library with the same date, place, favorites and albums. The originals go to Recently Deleted in Photos for 30 days. Photos will ask you once more.")
        }
    }

    // MARK: Header

    private var hero: (value: String, label: String, tint: Color) {
        let saving = model.eligible.reduce(Int64(0)) { $0 + max(0, $1.bytes - (model.after($1) ?? $1.bytes)) }
        if saving == 0 && model.totalSaved > 0 {
            return (DS.size(model.totalSaved), "saved so far", DS.Color.freed)
        }
        return (DS.size(saving), "from \(model.eligible.count.formatted()) video\(model.eligible.count == 1 ? "" : "s")", .primary)
    }

    private var controls: some View {
        HStack(spacing: DS.Space.m) {
            if !TestSetGuard.isLifted {
                StatusTag(text: "Test albums only", kind: .pending).fixedSize()
                    .help("Reclaim only changes test copies in “\(TestSetGuard.albumTitle)” and up to \(TestSetGuard.trialLimit) videos you put in “\(TestSetGuard.trialAlbumTitle)”.")
            }
            Text("Quality").font(DS.Font.body).foregroundStyle(DS.Color.secondaryText).fixedSize()
            GlassSegmentedPicker("Quality", selection: $model.defaultPreset.animation(.snappy), large: true) { $0.title }
        }
    }

    // MARK: Content

    private var noVideos: some View {
        ContentUnavailableView("No videos to shrink", systemImage: "video",
                               description: TestSetGuard.isLifted ? nil : Text("Add videos to an album named “\(TestSetGuard.trialAlbumTitle)” in Photos."))
            .padding(.vertical, 60)
    }

    @ViewBuilder
    private var content: some View {
        if let error = model.loadError {
            ContentUnavailableView("Couldn't read your videos", systemImage: "exclamationmark.triangle", description: Text(error))
        } else if model.isLoading {
            LoadingState(text: "Looking for videos…")
        } else if let summary = model.summary, summary.kind == .removal, summary.removed > 0 {
            DoneState(freed: DS.size(summary.saved), detail: "\(summary.removed) video\(summary.removed == 1 ? "" : "s") made smaller") {
                Button("Done") { model.summary = nil }.primaryAction()
            }
        } else if model.candidates.isEmpty {
            noVideos
        } else {
            VStack(alignment: .leading, spacing: 40) {
                // Only videos that can't be shrunk: say so instead of showing an empty grid.
                if model.eligible.isEmpty && model.hiddenByFilters == 0 && model.finished.isEmpty {
                    noVideos
                }
                if !model.eligible.isEmpty || model.hiddenByFilters > 0 {
                    VStack(alignment: .leading, spacing: DS.Space.l) {
                        MediaGrid(items: model.eligible, selection: selection, focus: $focus) { v, isSelected in
                            tile(v, isSelected: isSelected)
                        }
                        if model.hiddenByFilters > 0 {
                            HStack(spacing: DS.Space.s) {
                                Text("\(model.hiddenByFilters) more hidden by filters").foregroundStyle(DS.Color.secondaryText)
                                Button("Show All") { model.clearFilters() }.buttonStyle(.link)
                            }
                            .font(DS.Font.body)
                        }
                    }
                }
                if !model.finished.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        SectionHeader(title: "Made Smaller") {
                            Text("\(DS.size(model.totalSaved)) saved").font(DS.Font.body).foregroundStyle(DS.Color.freed)
                        }
                        MediaGrid(items: model.finished, selection: .constant([]), focus: $focus, isSelectable: false) { v, _ in
                            MediaTile(title: date(v), subtitle: "Saved \(DS.size(model.shrunk[v.id] ?? 0))",
                                      duration: duration(v.duration), isFavorite: v.isFavorite, showsCheck: false) {
                                Thumbnail(id: v.id)
                            }
                        }
                    }
                }
                if !model.excluded.isEmpty {
                    DisclosureGroup(isExpanded: $showExcluded) {
                        MediaGrid(items: model.excluded, selection: .constant([]), focus: $focus, isSelectable: false) { v, _ in
                            MediaTile(title: date(v), subtitle: v.excludedBecause, duration: duration(v.duration),
                                      isFavorite: v.isFavorite, showsCheck: false) {
                                Thumbnail(id: v.id).opacity(0.6)
                            }
                        }
                        .padding(.top, DS.Space.m)
                    } label: {
                        Text("Not Included · \(model.excluded.count) · \(DS.size(model.excluded.reduce(0) { $0 + $1.bytes }))")
                            .font(DS.Font.headline)
                    }
                }
            }
            .animation(.snappy, value: model.eligible.map(\.id))
            .animation(.snappy, value: model.finished.map(\.id))
        }
    }

    /// Only videos that can still start are selectable; the rest keep their state.
    private var selection: Binding<Set<String>> {
        Binding {
            model.checked
        } set: { new in
            let startable = Set(model.eligible.filter { model.status(of: $0.id).isStartable }.map(\.id))
            model.checked = model.checked.subtracting(startable).union(new.intersection(startable))
        }
    }

    private func tile(_ v: VideoCandidate, isSelected: Bool) -> some View {
        let status = model.status(of: v.id)
        return MediaTile(title: date(v), subtitle: subtitle(v, status), duration: duration(v.duration),
                         isFavorite: v.isFavorite, isSelected: isSelected && status.isStartable,
                         showsCheck: status.isStartable, status: tileStatus(status)) {
            Thumbnail(id: v.id)
        }
        .help(help(status) ?? "")
    }

    private func date(_ v: VideoCandidate) -> String {
        v.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? v.filename
    }

    private func subtitle(_ v: VideoCandidate, _ status: VideosModel.Status) -> String {
        switch status {
        case .ready(let saved): return "Ready · saves \(DS.size(saved))"
        case .waiting: return "Waiting"
        case .working(.downloading, let f?) where v.bytes > 0:
            return "\(DS.size(Int64(Double(v.bytes) * f))) of \(DS.size(v.bytes))"
        case .working(let phase, _): return phaseTitle(phase)
        case .cancelling: return "Cancelling"
        case .removing: return "Removing original"
        case .undoing: return "Undoing"
        case .done(let saved): return "Saved \(DS.size(saved))"
        case .skipped: return "Skipped"
        case .failed: return "Didn't work"
        case .idle:
            guard let after = model.after(v) else { return DS.size(v.bytes) }
            return "Saves \(model.isMeasured(v) ? "" : "about ")\(DS.size(max(0, v.bytes - after)))"
        }
    }

    private func tileStatus(_ status: VideosModel.Status) -> MediaTileStatus {
        switch status {
        case .working(let phase, let f): .working(phaseTitle(phase, f))
        case .cancelling: .working("Cancelling")
        case .removing: .working("Removing")
        case .undoing: .working("Undoing")
        case .ready: .done("Ready")
        case .done: .done("Saved")
        default: .idle
        }
    }

    private func help(_ status: VideosModel.Status) -> String? {
        switch status {
        case .skipped(let why), .failed(let why): why
        default: nil
        }
    }

    // MARK: Action bar

    @ViewBuilder
    private var actions: some View {
        let n = model.selectedIdle.count
        let saving = model.selectedIdle.reduce(Int64(0)) { $0 + max(0, $1.bytes - (model.after($1) ?? $1.bytes)) }
        if let error = model.lastError {
            Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(DS.Color.warning).lineLimit(2)
            Button { model.dismissError() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Dismiss")
            Spacer()
        } else if model.isRunning || (model.isPaused && !model.isRemoving) {
            // A narrow window with the details panel open has no room for everything.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DS.Space.l) { queueActions(compact: false) }
                HStack(spacing: DS.Space.m) { queueActions(compact: true) }
            }
        } else if model.isRemoving {
            ProgressView().controlSize(.small)
            Text("Removing originals · confirm in Photos’ dialog")
            Spacer()
        } else if model.readyCount > 0 {
            Text("\(model.readyCount) smaller cop\(model.readyCount == 1 ? "y is" : "ies are") ready")
                .font(DS.Font.bodyStrong).contentTransition(.numericText())
            Spacer()
            if n > 0 { Button("Shrink \(n) More") { model.start() }.secondaryAction() }
            Button("Compare…") { compareFirstReady() }.secondaryAction()
            Button(model.isRemoving ? "Removing…" : "Remove \(model.readyCount) Original\(model.readyCount == 1 ? "" : "s")…") {
                confirmRemove = true
            }
            .destructiveAction()
            .disabled(model.isRemoving)
        } else {
            if let summary = model.summary, summary.kind == .run {
                SummaryLine(summary: summary) { model.summary = nil }
            } else {
                Text("\(n) selected · saves \(Text(DS.size(saving)).bold().foregroundStyle(Color.primary))")
                    .foregroundStyle(DS.Color.secondaryText)
                if n > 0 {
                    Button("Deselect All") { model.deselectAll() }.buttonStyle(.link)
                        .keyboardShortcut("a", modifiers: [.command, .shift])
                }
            }
            Spacer()
            Button(n > 0 ? "Shrink \(n) Video\(n == 1 ? "" : "s")" : "Shrink Videos") {
                model.start()
            }
            .primaryAction()
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(n == 0)
        }
    }

    /// Running or paused: how much is left, the queue, and Cancel next to Pause or Resume.
    @ViewBuilder
    private func queueActions(compact: Bool) -> some View {
        let addable = model.addable.count
        if compact {
            EmptyView()
        } else if model.isRunning {
            ProgressView().controlSize(.small)
        } else {
            Image(systemName: "pause.circle.fill").foregroundStyle(DS.Color.secondaryText).accessibilityHidden(true)
        }
        Text(queueText(compact: compact)).lineLimit(1).fixedSize().contentTransition(.numericText())
        if !model.queue.isEmpty && !model.isCancellingAll {
            Button("Show Queue") { showsQueue = true }.buttonStyle(.link).fixedSize()
                .popover(isPresented: $showsQueue, arrowEdge: .top) { QueueList(model: model) }
        }
        Spacer()
        if !model.isCancellingAll {
            if addable > 0 {
                Button("Add \(addable) to Queue") { model.addToQueue() }.secondaryAction()
            } else if model.isPaused && model.readyCount > 0 && !compact {
                Button("Remove \(model.readyCount) Original\(model.readyCount == 1 ? "" : "s")…") { confirmRemove = true }
                    .destructiveAction()
            }
            Button("Cancel") { model.cancelAll() }.secondaryAction()
                .keyboardShortcut(".", modifiers: .command)
                .disabled(model.queue.isEmpty)
                .help("Stop and empty the queue")
            if model.isRunning {
                Button("Pause") { model.pause() }.secondaryAction()
                    .disabled(model.isPausing)
            } else {
                Button("Resume") { model.resume() }.primaryAction()
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
    }

    private func queueText(compact: Bool) -> String {
        if model.isCancellingAll { return "Cancelling…" }
        if model.isPausing { return "Pausing…" }
        if compact { return "\(model.pendingCount) left" }
        return "\(model.isRunning ? "Shrinking" : "Paused") · \(model.pendingCount) left"
    }

    private func compareFirstReady() {
        guard let v = model.allEligible.first(where: { if case .ready = model.status(of: $0.id) { true } else { false } }) else { return }
        focus = v.id
        showsInspector = true
        model.loadFullCompare(v.id)
    }

    private func duration(_ s: Double) -> String { Reclaim.duration(s) }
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
        .help("Filter by resolution, age or size")
    }
}

struct SummaryLine: View {
    let summary: VideosModel.Summary
    let dismiss: () -> Void
    @State private var showDetails = false

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: summary.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(summary.failed.isEmpty ? DS.Color.freed : DS.Color.warning)
            Text(text).lineLimit(1)
            if !summary.skipped.isEmpty || !summary.failed.isEmpty {
                Button("Details") { showDetails = true }
                    .buttonStyle(.link)
                    .popover(isPresented: $showDetails, arrowEdge: .top) { details }
            }
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless).foregroundStyle(.secondary).help("Dismiss")
        }
    }

    private var text: String {
        var parts: [String] = []
        switch summary.kind {
        case .run:
            if summary.ready > 0 { parts.append("\(summary.ready) ready (\(DS.size(summary.saved)))") }
        case .removal:
            parts.append("\(summary.removed) original\(summary.removed == 1 ? "" : "s") removed, \(DS.size(summary.saved)) saved")
        }
        if !summary.skipped.isEmpty { parts.append("\(summary.skipped.count) skipped") }
        if !summary.failed.isEmpty { parts.append("\(summary.failed.count) didn’t work") }
        return parts.isEmpty ? "Nothing to do" : parts.joined(separator: " · ")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            ForEach(summary.failed) { line in
                Label { VStack(alignment: .leading) { Text(line.name); Text(line.reason).font(DS.Font.label).foregroundStyle(DS.Color.secondaryText) } }
                    icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(DS.Color.warning) }
            }
            ForEach(summary.skipped) { line in
                Label { VStack(alignment: .leading) { Text(line.name); Text(line.reason).font(DS.Font.label).foregroundStyle(DS.Color.secondaryText) } }
                    icon: { Image(systemName: "forward.fill").foregroundStyle(.secondary) }
            }
        }
        .font(DS.Font.body)
        .padding(14)
        .frame(width: 360, alignment: .leading)
    }
}

/// The phase, with a percentage while one is known (downloading and re-encoding).
func phaseTitle(_ p: ReplaceEngine.Progress.Phase, _ fraction: Double?) -> String {
    guard let fraction, p == .downloading || p == .encoding else { return phaseTitle(p) }
    return "\(phaseTitle(p)) \(Int((fraction * 100).rounded(.down)))%"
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

/// A video's thumbnail from Photos, filling its frame.
struct Thumbnail: View {
    let id: String
    var duration: Double?
    var pixels: CGFloat = 400
    @State private var image: CGImage?

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .transition(.opacity)
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if let duration {
                    Text(ReclaimFormat.duration(duration))
                        .font(DS.Font.badge.monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .glassCapsule()
                        .padding(6)
                }
            }
            .animation(.easeOut(duration: 0.25), value: image != nil)
            .task(id: id) { image = await PhotoLibraryAccess.thumbnail(localIdentifier: id, pixels: pixels) }
    }
}

enum ReclaimFormat {
    static func duration(_ s: Double) -> String { Reclaim.duration(s) }
}
