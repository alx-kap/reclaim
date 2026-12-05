import AppKit
import SwiftUI
import ReclaimCore

/// "Save before deleting": copies a conversation's attachments to a folder the user picks.
/// Copies only; Messages is never changed.
struct SaveAttachmentsSheet: View {
    @Environment(AuditModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let chat: ConversationRecord

    enum Scope: Hashable { case notInPhotos, all }
    enum Phase { case choosing, running(AttachmentExporter.Progress), done(AttachmentExporter.Result), failed(String) }

    @State private var scope: Scope = .notInPhotos
    @State private var phase: Phase = .choosing
    @State private var task: Task<Void, Never>?

    private var items: [AttachmentExporter.Item] {
        let title = model.title(for: chat)
        return (model.messages?.attachments ?? [])
            .filter { $0.chatRowID == chat.rowID && $0.kind != .linkPreview }
            .filter { scope == .all || model.photoMatches[$0.rowID] == nil }
            .map { a in
                AttachmentExporter.Item(attachment: a, conversation: title,
                                        sender: a.isFromMe ? "Me" : model.senderName(a.senderHandle),
                                        inPhotos: model.photoMatches[a.rowID] != nil)
            }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Save Attachments").font(.title2.bold())
            Text(model.title(for: chat)).foregroundStyle(.secondary)
            switch phase {
            case .choosing: choosing
            case .running(let p):
                ProgressView(value: Double(p.done), total: Double(max(p.total, 1))) {
                    Text("\(p.done.formatted()) of \(p.total.formatted()) · \(bytes(p.bytes))").monospacedDigit()
                }
                HStack { Spacer(); Button("Stop") { task?.cancel() } }
            case .done(let r):
                Label("Saved \(r.exported.formatted()) items · \(bytes(r.bytes))", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                if r.notOnMac > 0 { Text("\(r.notOnMac.formatted()) not on this Mac").foregroundStyle(.secondary) }
                if !r.failures.isEmpty {
                    Text("\(r.failures.count.formatted()) couldn't be copied").foregroundStyle(.orange)
                        .help(r.failures.prefix(20).joined(separator: "\n"))
                }
                HStack {
                    Spacer()
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([r.folder]) }
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            case .failed(let e):
                Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
            }
        }
        .padding(20)
        .frame(width: 440)
        .onDisappear { task?.cancel() }
    }

    private var choosing: some View {
        let xs = items
        let local = xs.filter(\.attachment.isOnDisk)
        return VStack(alignment: .leading, spacing: 16) {
            Picker("Attachments", selection: $scope) {
                Text("Not in Photos").tag(Scope.notInPhotos)
                Text("All").tag(Scope.all)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            LabeledContent("To save", value: "\(local.count.formatted()) items · \(bytes(local.reduce(0) { $0 + $1.attachment.bytes }))")
                .monospacedDigit()
            if local.count < xs.count {
                LabeledContent("Not on this Mac", value: "\((xs.count - local.count).formatted()) items")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Choose Folder…") { choose(xs) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(local.isEmpty)
            }
        }
    }

    private func choose(_ xs: [AttachmentExporter.Item]) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        phase = .running(.init(done: 0, total: xs.filter(\.attachment.isOnDisk).count, bytes: 0))
        task = Task {
            do {
                let r = try await AttachmentExporter.export(xs, to: parent) { p in
                    Task { @MainActor in if case .running = phase { phase = .running(p) } }
                }
                phase = .done(r)
            } catch AttachmentExporter.ExportError.notEnoughSpace(let needed, let available) {
                phase = .failed("Not enough space: needs \(bytes(needed)), \(bytes(available)) free")
            } catch is CancellationError {
                phase = .failed("Stopped. Files copied so far are in the folder.")
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }
}
