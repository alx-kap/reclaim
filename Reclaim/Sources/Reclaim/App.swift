import SwiftUI
import ReclaimCore

@main
struct ReclaimApp: App {
    var body: some Scene {
        WindowGroup("Reclaim") {
            Group {
                if CommandLine.arguments.contains("--spike") {
                    SpikeView()
                } else {
                    PlaceholderView()
                }
            }
            .frame(minWidth: 720, minHeight: 480)
        }
    }
}

/// Replaced in Milestone 1 by the storage audit dashboard (docs/PLAN.md).
struct PlaceholderView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "icloud.and.arrow.down")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Reclaim")
                .font(.largeTitle.bold())
            Text("Storage audit coming in Milestone 1.")
                .foregroundStyle(.secondary)
        }
        .padding(40)
    }
}
