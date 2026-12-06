import SwiftUI
import ReclaimCore

@main
struct ReclaimApp: App {
    @State private var model = AuditModel()
    @State private var nav = AppNavigation()
    @State private var videos = VideosModel()
    @State private var cleanup = MessagesCleanupModel()
    @State private var similar = SimilarModel()
    @State private var clutter = ClutterModel()

    var body: some Scene {
        WindowGroup("Reclaim") {
            Group {
                if CommandLine.arguments.contains("--gallery") {
                    ComponentGallery()
                } else if CommandLine.arguments.contains("--spike") {
                    SpikeView()
                } else {
                    RootView()
                }
            }
            .environment(model)
            .environment(nav)
            .environment(videos)
            .environment(cleanup)
            .environment(similar)
            .environment(clutter)
            .frame(minWidth: 1100, minHeight: 700)
            // `--light` / `--dark` force an appearance, for checking both.
            .preferredColorScheme(CommandLine.arguments.contains("--light") ? .light
                                  : CommandLine.arguments.contains("--dark") ? .dark : nil)
        }
        .defaultSize(width: 1280, height: 860)
        .commands { ReclaimCommands(model: model, nav: nav, similar: similar) }

        Settings {
            SettingsView()
                .environment(model)
                .environment(videos)
        }
    }
}

/// Menu bar commands, so every feature is reachable from the keyboard.
struct ReclaimCommands: Commands {
    let model: AuditModel
    let nav: AppNavigation
    @Bindable var similar: SimilarModel

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Export Audit…") { exportAudit(model) }
                .keyboardShortcut("e")
        }
        CommandGroup(before: .toolbar) {
            Button("Check Again") { model.checkAgain() }
                .keyboardShortcut("r")
            Button("Check iCloud…") { nav.showsICloudSheet = true }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Picker("Sort Similar Photos By", selection: $similar.sort) {
                ForEach(SimilarModel.Sort.allCases) { Text($0.rawValue).tag($0) }
            }
            Divider()
        }
        CommandMenu("Go") {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { i, item in
                Button(item.title) { nav.section = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
        }
    }
}
