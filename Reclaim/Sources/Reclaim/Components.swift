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
