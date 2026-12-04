import AppKit
import SwiftUI
import ReclaimCore

/// Clean Up Messages: one guided flow. Texts are never touched; only photos and videos.
struct CleanupFlowView: View {
    @Environment(AuditModel.self) private var model
    @Bindable var session: CleanupSession

    var body: some View {
        VStack(spacing: 0) {
            StepBar(step: session.step)
            Divider()
            Group {
                switch session.step {
                case .find: FindStep(session: session)
                case .review: ReviewStep(session: session)
                case .save: SaveStep(session: session)
                case .remove: RemoveStep(session: session)
                case .done: DoneStep(session: session)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .animation(.smooth, value: session.step)
        }
        .onAppear {
            if session.plan == nil { session.prepare(model) }
            session.watch()
        }
        .onChange(of: model.photoMatches.count) { if session.step <= .review, session.step == .find { session.prepare(model) } }
    }
}

private struct StepBar: View {
    let step: CleanupSession.Step
    private let steps: [(CleanupSession.Step, String)] = [(.find, "Find"), (.review, "Review"), (.save, "Save"), (.remove, "Remove"), (.done, "Done")]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(steps, id: \.0) { s, title in
                HStack(spacing: 6) {
                    Image(systemName: s < step ? "checkmark.circle.fill" : s == step ? "circle.inset.filled" : "circle")
                        .foregroundStyle(s <= step ? Color.accentColor : .secondary)
                    Text(title).foregroundStyle(s == step ? .primary : .secondary)
                }
                if s != .done { Rectangle().fill(.separator).frame(width: 24, height: 1) }
            }
        }
        .font(.callout)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }
}

// MARK: Find

private struct FindStep: View {
    @Environment(AuditModel.self) private var model
    let session: CleanupSession

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            if model.matchScan.isRunning && model.photoMatches.isEmpty {
                ProgressView("Comparing Messages with your Photos library…")
            } else if let plan = session.plan {
                VStack(spacing: 8) {
                    Text(bytes(plan.inPhotos.bytes))
                        .font(.system(size: 64, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText())
                    Text("already in your Photos library").font(.title2)
                    Text("\(plan.inPhotos.count.formatted()) photos and videos in Messages · your texts stay")
                        .foregroundStyle(.secondary)
                }
                if plan.notInPhotos.count > 0 {
                    Label("\(bytes(plan.notInPhotos.bytes)) more in large videos that aren't in Photos", systemImage: "video")
                        .foregroundStyle(.secondary)
                }
                Button { session.step = .review } label: { Text("Review").frame(minWidth: 140) }
                    .controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Text("Read Messages first: Full Disk Access is needed.").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(32)
    }
}

// MARK: Review

private struct ReviewStep: View {
    @Environment(AuditModel.self) private var model
    let session: CleanupSession
    @State private var expanded: Set<Int64> = []

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(session.plan?.groups ?? []) { g in groupRow(g) }
                }
                .padding(20)
            }
            Divider()
            let t = session.selectedTotals
            HStack {
                Button("Back") { session.step = .find }
                Spacer()
                Text("\(bytes(t.bytes)) · \(t.count.formatted()) items · \(t.conversations.formatted()) conversations")
                    .monospacedDigit().foregroundStyle(.secondary)
                Button("Continue") { session.continueFromReview(model) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(t.count == 0)
            }
            .padding(14)
        }
    }

    private func groupRow(_ g: CleanupPlan.Group) -> some View {
        let n = session.selectedCount(g)
        let chat = model.messages?.conversations.first { $0.rowID == g.chatRowID }
        let title = chat.map { model.title(for: $0) } ?? "Conversation"
        let isOpen = expanded.contains(g.chatRowID)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button { session.setGroup(g, selected: n < g.entries.count) } label: {
                    Image(systemName: n == 0 ? "square" : n == g.entries.count ? "checkmark.square.fill" : "minus.square.fill")
                        .font(.title3).foregroundStyle(n == 0 ? Color.secondary : Color.accentColor)
                }
                .buttonStyle(.plain)
                .help(n < g.entries.count ? "Select all" : "Select none")
                .accessibilityLabel("Select \(title)")
                .accessibilityValue(n == 0 ? "none" : n == g.entries.count ? "all" : "some")
                Avatar(title: title, isGroup: chat?.isGroup ?? false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(1)
                    Text("\(n.formatted()) of \(g.entries.count.formatted()) · \(bytes(g.entries.filter { session.selection.contains($0.id) }.reduce(0) { $0 + $1.attachment.bytes }))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                HStack(spacing: 3) {
                    ForEach(g.entries.prefix(6)) { e in AttachmentThumb(path: e.attachment.path, kind: e.attachment.kind, size: 34) }
                }
                Button { withAnimation(.snappy) { if isOpen { expanded.remove(g.chatRowID) } else { expanded.insert(g.chatRowID) } } } label: {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .buttonStyle(.borderless)
            }
            if isOpen {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                    ForEach(g.entries) { e in ReviewTile(entry: e, selected: session.selection.contains(e.id)) { session.toggle(e.id) } }
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ReviewTile: View {
    let entry: CleanupPlan.Entry
    let selected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    AttachmentThumb(path: entry.attachment.path, kind: entry.attachment.kind, size: 88)
                        .opacity(selected ? 1 : 0.45)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : .white)
                        .background(Circle().fill(.black.opacity(0.3)))
                        .padding(4)
                }
                Text(bytes(entry.attachment.bytes)).font(.caption2).monospacedDigit()
                Text(entry.inPhotos ? "In Photos" : "Not in Photos")
                    .font(.caption2).foregroundStyle(entry.inPhotos ? .green : .orange)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: Save

private struct SaveStep: View {
    @Environment(AuditModel.self) private var model
    let session: CleanupSession
    @State private var running = false
    @State private var error: String?
    @State private var confirmSkip = false

    var body: some View {
        let items = session.needsSaving
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 44)).foregroundStyle(.tint)
            Text("Save \(items.count.formatted()) videos first").font(.title.bold())
            Text("\(bytes(items.reduce(0) { $0 + $1.attachment.bytes })) that isn't in your Photos library").foregroundStyle(.secondary)
            if running { ProgressView().controlSize(.small) }
            if let error { Text(error).foregroundStyle(.orange) }
            HStack {
                Button("Back") { session.step = .review }
                Button("Remove Without Saving") { confirmSkip = true }
                Button("Save to Folder…") { saveToFolder(items) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(running)
            }
            Spacer()
        }
        .padding(32)
        .confirmationDialog("Remove these videos without saving them?", isPresented: $confirmSkip) {
            Button("Remove Without Saving", role: .destructive) { session.saved = true; session.beginRemoval(model) }
        } message: {
            Text("They aren't in your Photos library. Once deleted in Messages they can't be recovered.")
        }
    }

    private func saveToFolder(_ items: [CleanupPlan.Entry]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        running = true
        let xs = items.map { e in
            AttachmentExporter.Item(attachment: e.attachment,
                                    conversation: model.messages?.conversations.first { $0.rowID == e.attachment.chatRowID }.map { model.title(for: $0) } ?? "Messages",
                                    sender: e.attachment.isFromMe ? "Me" : model.senderName(e.attachment.senderHandle), inPhotos: false)
        }
        Task {
            do {
                let r = try await AttachmentExporter.export(xs, to: parent)
                running = false
                if r.failures.isEmpty && r.exported == xs.count {
                    session.saved = true
                    NSWorkspace.shared.activateFileViewerSelecting([r.folder])
                    session.beginRemoval(model)
                } else {
                    error = "\(r.failures.count + xs.count - r.exported) couldn't be saved. Nothing was removed."
                }
            } catch {
                running = false
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: Remove

private struct RemoveStep: View {
    @Environment(AuditModel.self) private var model
    let session: CleanupSession
    @State private var confirmFinish = false

    var body: some View {
        let all = session.overall
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(bytes(all.removedBytes)).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText()).animation(.smooth, value: all.removedBytes)
                    Text("freed of \(bytes(all.removedBytes + all.remainingBytes))").foregroundStyle(.secondary)
                }
                Spacer()
                LiveDot(active: session.present != nil)
            }
            .padding(.horizontal, 24).padding(.top, 18)
            ProgressView(value: all.fraction).padding(.horizontal, 24).padding(.vertical, 10)
                .animation(.smooth, value: all.fraction)
            if let item = session.current {
                ConversationTask(session: session, item: item)
                    .id(item.id)
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            }
            Divider()
            HStack {
                Text(session.upNext.isEmpty ? "Last conversation" : "\(session.upNext.count.formatted()) more conversations")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Finish") { confirmFinish = true }
            }
            .padding(14)
        }
        .animation(.smooth, value: session.current?.id)
        .confirmationDialog("Finish now?", isPresented: $confirmFinish) {
            Button("Finish") { session.finish() }
        } message: {
            Text("What you haven't deleted stays in Messages.")
        }
    }
}

private struct LiveDot: View {
    let active: Bool
    @State private var pulse = false

    var body: some View {
        Label(active ? "Watching Messages" : "Starting…", systemImage: "circle.fill")
            .labelStyle(.titleAndIcon)
            .font(.callout)
            .foregroundStyle(.secondary)
            .symbolEffect(.pulse, isActive: active)
            .tint(.green)
    }
}

private struct ConversationTask: View {
    @Environment(AuditModel.self) private var model
    let session: CleanupSession
    let item: CleanupItem

    private var chat: ConversationRecord? { model.messages?.conversations.first { $0.rowID == item.chatRowID } }

    var body: some View {
        let p = session.progress(item)
        let title = chat.map { model.title(for: $0) } ?? "Conversation"
        let remaining = (model.messages?.attachments ?? [])
            .filter { item.attachments[$0.guid] != nil && (session.present?.contains($0.guid) ?? true) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Avatar(title: title, isGroup: chat?.isGroup ?? false).scaleEffect(1.6).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title2.bold())
                    Text("\(p.remainingCount.formatted()) left · \(bytes(p.remainingBytes))").foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button("Skip") { withAnimation { session.skip(item) } }
                Button("Open in Messages") { openMessages() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
            Text("In Messages, click the conversation's name, then Photos. Select these and delete them.")
                .foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                    ForEach(remaining, id: \.guid) { a in
                        VStack(spacing: 2) {
                            AttachmentThumb(path: a.isOnDisk ? a.path : nil, kind: a.kind, size: 80)
                            Text(a.date?.formatted(date: .abbreviated, time: .omitted) ?? "").font(.caption2).foregroundStyle(.secondary)
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.snappy, value: remaining.count)
            }
        }
        .padding(24)
    }

    /// One-to-one chats open at the person; otherwise just Messages. Opening changes nothing.
    private func openMessages() {
        if let c = chat, !c.isGroup, let handle = c.participants.first,
           let url = URL(string: "sms:" + (handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle)) {
            NSWorkspace.shared.open(url)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }
}

// MARK: Done

private struct DoneStep: View {
    @Environment(AuditModel.self) private var model
    let session: CleanupSession

    var body: some View {
        let all = session.overall
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "checkmark.seal.fill").font(.system(size: 56)).foregroundStyle(.green)
                .symbolEffect(.bounce, value: session.step)
            Text("\(bytes(all.removedBytes)) freed").font(.system(size: 40, weight: .bold, design: .rounded))
            Text("\(all.removedCount.formatted()) photos and videos removed from Messages").foregroundStyle(.secondary)
            SavingsCheckCard().frame(maxWidth: 560)
            Button("Start Over") { session.startOver(model) }
            Spacer()
        }
        .padding(32)
    }
}

/// Before and after, by Apple's figure and by Reclaim's measurement.
struct SavingsCheckCard: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let measuredNow = model.messagesBreakdown?.total.bytes ?? 0
        Card(title: "Messages in iCloud") {
            if let base = model.savingsBaseline {
                let freed = base.freed(appleNowGB: model.appleFigures.messagesGB, measuredNow: measuredNow)
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                    GridRow {
                        Text("")
                        Text("Apple says").font(.caption).foregroundStyle(.secondary)
                        Text("Reclaim measured").font(.caption).foregroundStyle(.secondary)
                    }
                    GridRow {
                        Text("Before · \(base.takenAt.formatted(date: .abbreviated, time: .omitted))")
                        gbField(Binding(get: { model.savingsBaseline?.appleMessagesGB }, set: { model.savingsBaseline?.appleMessagesGB = $0 }))
                        Text(bytes(base.measuredBytes)).monospacedDigit()
                    }
                    GridRow {
                        Text("Now")
                        gbField($model.appleFigures.messagesGB)
                        Text(bytes(measuredNow)).monospacedDigit()
                    }
                    Divider().gridCellColumns(3)
                    GridRow {
                        Text("Freed").bold()
                        Text(freed.apple.map(bytes) ?? "—").bold().monospacedDigit()
                        Text(bytes(freed.measured)).bold().monospacedDigit()
                    }
                }
            } else {
                Text("No starting point").foregroundStyle(.secondary)
            }
        }
        .help("Apple's figure is in System Settings → Apple Account → iCloud. It can take a day to update.")
    }

    private func gbField(_ value: Binding<Double?>) -> some View {
        TextField("GB", value: value, format: .number)
            .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 90)
    }
}
