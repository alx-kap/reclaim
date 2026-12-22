import AppKit
import ScreenCaptureKit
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
            // Demo screenshots are taken while another app is in front: draw controls as active.
            .modifier(DemoActiveLook())
            .task { await takeDemoShot() }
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
            Picker("Sort Similar Photos By", selection: $similar.sort) {
                ForEach(SimilarModel.Sort.allCases) { Text($0.rawValue).tag($0) }
            }
            Divider()
        }
        if DemoLibrary.isActive {
            CommandMenu("Demo") {
                Button("Save Window Screenshot") { Task { await saveDemoScreenshot(name: nav.section?.title ?? "screen") } }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
            }
        }
        CommandMenu("Go") {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { i, item in
                Button(item.title) { nav.section = item }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
        }
    }
}

/// Demo mode only: saves the main window as it looks on screen (Retina PNG, no shadow) in
/// ~/Library/Caches/Reclaim Demo/screenshots, for the README and website. Uses ScreenCaptureKit,
/// so macOS asks once for Screen Recording permission for the demo copy.
@MainActor
func saveDemoScreenshot(name: String) async {
    guard let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) && $0.frame.width > 800 }) else { return }
    let file = name.lowercased().replacingOccurrences(of: " ", with: "-") + ".png"
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scWindow = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
            throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "window not shareable"])
        }
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()
        config.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        config.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let dir = ReclaimPaths.demo.appending(path: "screenshots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appending(path: file))
    } catch {
        NSSound.beep()
        try? "\(error)".write(to: ReclaimPaths.demo.appending(path: "screenshot-error.txt"), atomically: true, encoding: .utf8)
    }
}

extension ReclaimApp {
    /// `--demo --demo-shot <screen>` (a sidebar item's raw value, or "welcome" with `--welcome`):
    /// opens that screen, saves its screenshot and quits. One launch per screen, so the window is
    /// frontmost and drawn active.
    @MainActor
    func takeDemoShot() async {
        let args = CommandLine.arguments
        guard DemoLibrary.isActive, let i = args.firstIndex(of: "--demo-shot"), i + 1 < args.count else { return }
        let name = args[i + 1]
        try? await Task.sleep(for: .seconds(1))
        if name == "videos" || name == "queue" {
            // A few of the biggest savings checked, one open in the side panel.
            videos.refresh()
            let ranked = videos.candidates.sorted {
                ($0.estimatedBytes(videos.defaultPreset) ?? 0) > ($1.estimatedBytes(videos.defaultPreset) ?? 0)
            }.filter { !$0.isFavorite }
            videos.checked = Set(ranked.dropFirst().prefix(3).map(\.id))
            videos.pendingFocus = ranked.dropFirst(2).first?.id
        }
        if let item = SidebarItem(rawValue: name) { nav.section = item }
        if name == "queue" {   // The same screen with the checked videos being worked on.
            nav.section = .videos
            videos.start()
            videos.checked.formUnion(videos.eligible.filter { !$0.isFavorite && videos.status(of: $0.id).isIdle }.prefix(2).map(\.id))
        }
        try? await Task.sleep(for: .seconds(3))
        NSApp.activate()
        NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }?.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .seconds(1))
        await saveDemoScreenshot(name: name)
        NSApp.terminate(nil)
    }
}

/// In demo mode, controls draw as if the window were key (see `saveDemoScreenshot`).
struct DemoActiveLook: ViewModifier {
    func body(content: Content) -> some View {
        if DemoLibrary.isActive { content.environment(\.controlActiveState, .key) } else { content }
    }
}
