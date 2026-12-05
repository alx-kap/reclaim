import AppKit
import SwiftUI
import ReclaimCore

/// Typing in Apple's own figures (there is no API for them). Saving a Messages figure also
/// records it as a reading, so Clean Up Messages can follow it over time.
struct CheckICloudSheet: View {
    @Environment(AuditModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AppleFigures()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Check iCloud").font(.system(size: 22, weight: .bold))
                Text("System Settings › Apple Account › iCloud").font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
            }
            Button("Open iCloud Settings") { NSWorkspace.shared.open(ICloudFiguresForm.settingsURL) }.secondaryAction()
            ICloudFiguresForm(figures: $draft)
            if let last = model.icloudReadings.latest {
                Text("Last checked \(last.date.formatted(date: .abbreviated, time: .omitted)) · Messages \(last.gb.formatted()) GB")
                    .font(.system(size: 14)).foregroundStyle(DS.Color.secondaryText)
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).secondaryAction()
                Button("Save") { save() }.keyboardShortcut(.defaultAction).primaryAction()
            }
        }
        .padding(32)
        .frame(width: 480)
        .onAppear {
            draft = model.appleFigures
            if draft.messagesGB == nil { draft.messagesGB = model.icloudReadings.latest?.gb }
        }
    }

    private func save() {
        let previousMessages = model.appleFigures.messagesGB ?? model.icloudReadings.latest?.gb
        model.appleFigures = draft
        if let gb = draft.messagesGB, gb > 0, gb != previousMessages || model.icloudReadings.latest == nil {
            model.addICloudReading(gb)
        }
        dismiss()
    }
}

/// The figures as rows of GB fields, plus the plan. Used by the sheet and by Settings.
struct ICloudFiguresForm: View {
    @Binding var figures: AppleFigures

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings:icloud")!
    private static let plans: [Double] = [50, 200, 2_000, 6_000, 12_000]

    var body: some View {
        GroupedRows {
            field("Photos", $figures.photosGB)
            GroupDivider()
            field("Messages", $figures.messagesGB)
            GroupDivider()
            field("Backups", $figures.backupsGB)
            GroupDivider()
            field("Everything else", $figures.otherGB)
            GroupDivider()
            HStack(spacing: DS.Space.l) {
                Text("Plan")
                Spacer()
                Picker("Plan", selection: $figures.planGB) {
                    Text("Not set").tag(Double?.none)
                    ForEach(Self.plans, id: \.self) { Text(DS.size(bytesFromGB($0))).tag(Double?.some($0)) }
                }
                .labelsHidden().fixedSize()
            }
            .padding(.horizontal, DS.Space.l).padding(.vertical, 10)
        }
        .font(DS.Font.body)
    }

    private func field(_ title: String, _ value: Binding<Double?>) -> some View {
        HStack(spacing: DS.Space.l) {
            Text(title)
            Spacer()
            TextField(title, value: value, format: .number, prompt: Text("—"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 110)
            Text("GB").foregroundStyle(DS.Color.secondaryText).frame(width: 24, alignment: .leading)
        }
        .padding(.horizontal, DS.Space.l).padding(.vertical, 10)
    }
}
