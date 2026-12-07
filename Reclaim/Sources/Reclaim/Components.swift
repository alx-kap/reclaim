import SwiftUI
import ReclaimCore

/// Long-form size ("1.23 GB"), for details where the exact figure matters. Screens use `DS.size`.
func bytes(_ b: Int64) -> String { ByteFormat.string(b) }

/// Shown where a section needs a permission it doesn't have.
struct PermissionNeeded: View {
    let title: String
    let message: String
    let button: String
    let action: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "lock")
        } description: {
            Text(message)
        } actions: {
            Button(button, action: action).primaryAction()
        }
    }
}

/// Messages tabs before Reclaim may read Messages.
struct MessagesAccessNeeded: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        if model.messagesAccess == .noMessagesDatabase {
            ContentUnavailableView("No Messages on This Mac", systemImage: "message")
        } else {
            PermissionNeeded(title: "Allow Reclaim to Read Messages",
                             message: "Reclaim reads a copy and never changes Messages.",
                             button: "Allow") { Task { await model.allowMessages() } }
        }
    }
}

/// What a screen shows while it reads data for the first time.
struct LoadingState: View {
    let text: String

    var body: some View {
        VStack(spacing: DS.Space.m) {
            ProgressView().controlSize(.large)
            Text(text).font(.system(size: 17)).foregroundStyle(DS.Color.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 60)
        .accessibilityElement(children: .combine)
    }
}
