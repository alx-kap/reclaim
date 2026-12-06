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
            .pickerStyle(.radioGroup)
        }
        .font(DS.Font.body)
        .padding(DS.Space.xl)
    }
}

private struct ExportSettings: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        HStack {
            Text("Audit as Markdown and CSV").font(DS.Font.body)
            Spacer()
            Button("Export Audit…") { exportAudit(model) }
                .disabled(model.photosBreakdown == nil && model.messagesBreakdown == nil)
        }
        .padding(DS.Space.xl)
    }
}
