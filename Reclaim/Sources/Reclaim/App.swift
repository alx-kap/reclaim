import SwiftUI
import ReclaimCore

@main
struct ReclaimApp: App {
    @State private var model = AuditModel()

    var body: some Scene {
        WindowGroup("Reclaim") {
            Group {
                if CommandLine.arguments.contains("--gallery") {
                    ComponentGallery()
                } else if CommandLine.arguments.contains("--spike") {
                    SpikeView()
                } else {
                    RootView()
                        .environment(model)
                }
            }
            .frame(minWidth: 1100, minHeight: 700)
        }
        .defaultSize(width: 1280, height: 860)
    }
}
