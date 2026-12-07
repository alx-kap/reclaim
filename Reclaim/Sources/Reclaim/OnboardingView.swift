import AppKit
import Combine
import SwiftUI
import ReclaimCore

/// First run: one line about the app, the three permissions, Continue (docs/UI-OVERHAUL.md, Welcome mockup).
struct OnboardingView: View {
    @Environment(AuditModel.self) private var model
    var onContinue: () -> Void = {}
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    /// Drives the entrance: header, permissions and footer ease in one after another.
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var photosOK: Bool { model.photosAccess == .authorized || model.photosAccess == .limited }
    private var messagesOK: Bool { model.messagesAccess.isGranted }

    var body: some View {
        VStack(spacing: 32) {
            VStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 22).fill(DS.Color.photos)
                    .frame(width: 88, height: 88)
                    .overlay { Image(systemName: "icloud.and.arrow.down").font(.system(size: 42, weight: .medium)).foregroundStyle(.white) }
                    .accessibilityHidden(true)
                Text("Welcome to Reclaim").font(.system(size: 34, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text("See what fills your iCloud and get space back.").font(.system(size: 19)).foregroundStyle(DS.Color.secondaryText)
            }
            .multilineTextAlignment(.center)
            .entrance(appeared, step: 0, reduceMotion: reduceMotion)

            GroupedRows {
                PermissionRow(symbol: "photo.on.rectangle", tint: DS.Color.photos, title: "Photos",
                              note: photosNote, isGranted: photosOK,
                              button: model.photosAccess == .notDetermined ? "Allow" : "Open Settings", isPrimary: true) {
                    if model.photosAccess == .notDetermined { Task { await model.requestPhotos() } }
                    else { NSWorkspace.shared.open(PhotoLibraryAccess.settingsURL) }
                }
                GroupDivider(inset: 76)
                PermissionRow(symbol: "message", tint: DS.Color.messages, title: "Messages",
                              detail: "Read only", note: messagesNote, isGranted: messagesOK,
                              button: "Allow", isPrimary: photosOK, isEnabled: model.messagesAccess != .noMessagesDatabase) {
                    Task { await model.allowMessages() }
                }
                GroupDivider(inset: 76)
                PermissionRow(symbol: "person.crop.circle", tint: Color.gray, title: "Contacts",
                              detail: "Optional · shows names", isGranted: model.contactsAccess,
                              button: "Allow", isPrimary: false) {
                    Task { await model.requestContacts() }
                }
            }
            .entrance(appeared, step: 1, reduceMotion: reduceMotion)

            HStack(spacing: DS.Space.l) {
                Label("Everything stays on this Mac. Nothing is deleted without you.", systemImage: "lock")
                    .font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                Spacer(minLength: DS.Space.l)
                Button("Continue") { model.onboardingDone = true; onContinue() }
                    .primaryAction()
                    .keyboardShortcut(.defaultAction)
                    .disabled(!photosOK)
                    .animation(.snappy, value: photosOK)
            }
            .entrance(appeared, step: 2, reduceMotion: reduceMotion)
        }
        .padding(48)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(timer) { _ in withAnimation(.snappy) { model.refreshPermissions() } }
        .onAppear { appeared = true }
    }

    private var photosNote: String? {
        switch model.photosAccess {
        case .limited: "Only the photos you picked are measured."
        case .denied: "Turned off in System Settings."
        default: nil
        }
    }

    private var messagesNote: String? {
        switch model.messagesAccess {
        case .noMessagesDatabase: "Messages hasn't been used on this Mac."
        case .needs(let folders) where folders == [.attachments] && !model.isRequestingMessages: "Attachments not allowed yet."
        default: nil
        }
    }
}

private struct PermissionRow: View {
    let symbol: String
    let tint: Color
    let title: String
    var detail: String?
    var note: String?
    let isGranted: Bool
    let button: String
    let isPrimary: Bool
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.l) {
            RoundedRectangle(cornerRadius: 10).fill(isGranted ? DS.Color.freed : tint)
                .frame(width: 40, height: 40)
                .overlay {
                    Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(.white)
                        .symbolEffect(.bounce, value: isGranted)
                }
                .overlay(alignment: .bottomTrailing) {
                    if isGranted {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, DS.Color.freed)
                            .background(Circle().fill(.background).padding(1))
                            .offset(x: 6, y: 6)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.Font.rowTitle)
                if let detail { Text(detail).font(.system(size: 14)).foregroundStyle(DS.Color.secondaryText) }
                if let note { Text(note).font(.system(size: 14)).foregroundStyle(DS.Color.warning) }
            }
            Spacer(minLength: DS.Space.l)
            Group {
                if isGranted {
                    Label("Allowed", systemImage: "checkmark").font(DS.Font.bodyStrong).foregroundStyle(DS.Color.freed)
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                } else if isPrimary {
                    Button(button, action: action).primaryAction().disabled(!isEnabled)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else {
                    Button(button, action: action).secondaryAction().disabled(!isEnabled)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: isGranted)
        .animation(.snappy, value: isPrimary)
    }
}

