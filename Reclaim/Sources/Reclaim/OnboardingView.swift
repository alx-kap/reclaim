import AppKit
import Combine
import SwiftUI
import ReclaimCore

/// First run: the read-only promise and the three permissions.
struct OnboardingView: View {
    @Environment(AuditModel.self) private var model
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Reclaim").font(.largeTitle.bold())
                Text("See where your iCloud storage goes and what you could get back.")
                    .font(.title3).foregroundStyle(.secondary)
            }
            Label {
                Text("**This audit only reads.** It doesn't change, move or delete anything in Photos or Messages. Everything stays on your Mac.")
            } icon: { Image(systemName: "lock.shield").foregroundStyle(.green) }

            VStack(spacing: 12) {
                PermissionRow(
                    title: "Photos", symbol: "photo.on.rectangle",
                    detail: "To measure every photo and video, including ones stored only in iCloud.",
                    state: photosState,
                    action: model.photosAccess == .notDetermined
                        ? ("Allow…", allowPhotos)
                        : ("Open Settings", { _ = NSWorkspace.shared.open(PhotoLibraryAccess.settingsURL) }))
                PermissionRow(
                    title: "Full Disk Access", symbol: "message",
                    detail: "To read a copy of your Messages database. macOS has no prompt for this: click Open Settings, then turn on Reclaim (or add it with +).",
                    state: fdaState,
                    action: ("Open Settings", { _ = NSWorkspace.shared.open(FullDiskAccess.settingsURL) }))
                PermissionRow(
                    title: "Contacts (optional)", symbol: "person.crop.circle",
                    detail: "To show names instead of phone numbers in Messages.",
                    state: model.contactsAccess ? .granted : .optional,
                    action: ("Allow…", allowContacts))
            }

            HStack {
                Spacer()
                Button("Continue") { model.onboardingDone = true }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.photosAccess != .authorized && model.photosAccess != .limited
                              && model.fullDiskAccess != .granted)
            }
        }
        .padding(40)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(timer) { _ in model.refreshPermissions() }
    }

    private func allowPhotos() { Task { await model.requestPhotos() } }
    private func allowContacts() { Task { await model.requestContacts() } }

    private var photosState: PermissionRow.State {
        switch model.photosAccess {
        case .authorized: .granted
        case .limited: .partial("Limited: only the photos you picked are measured.")
        case .notDetermined: .needed
        case .denied: .denied
        }
    }

    private var fdaState: PermissionRow.State {
        switch model.fullDiskAccess {
        case .granted: .granted
        case .noMessagesDatabase: .partial("Messages hasn't been used on this Mac.")
        default: .needed
        }
    }
}

struct PermissionRow: View {
    enum State: Equatable { case granted, needed, denied, optional, partial(String) }

    let title: String
    let symbol: String
    let detail: String
    let state: State
    let action: (String, () -> Void)

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if case .partial(let note) = state { Text(note).font(.caption).foregroundStyle(.orange) }
                if state == .denied { Text("Turned off in System Settings.").font(.caption).foregroundStyle(.orange) }
            }
            Spacer()
            if state == .granted {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button(action.0, action: action.1)
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}
