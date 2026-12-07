import SwiftUI
import ReclaimCore

/// Reclaim → Settings… (⌘,).
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("Videos", systemImage: "video") { VideoSettings() }
            Tab("Export", systemImage: "square.and.arrow.up") { ExportSettings() }
        }
        .frame(width: 500)
    }
}

private struct VideoSettings: View {
    @Environment(VideosModel.self) private var videos

    var body: some View {
        @Bindable var videos = videos
        Form {
            Picker("Default quality", selection: $videos.defaultPreset) {
                ForEach(ReencodeProfile.Preset.allCases) { Text($0.title).tag($0) }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ExportSettings: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        Form {
            LabeledContent("Audit as Markdown and CSV") {
                Button("Export Audit…") { exportAudit(model) }
                    .disabled(model.photosBreakdown == nil && model.messagesBreakdown == nil)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }
}
