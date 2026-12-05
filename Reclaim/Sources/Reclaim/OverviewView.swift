import SwiftUI
import ReclaimCore

struct OverviewView: View {
    @Environment(AuditModel.self) private var model
    let open: (SidebarItem) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Overview").font(.largeTitle.bold())
                YourICloudCard()
                LeversCard()
            }
            .padding(24)
        }
    }
}

/// Apple's figures (typed in) next to what Reclaim measured.
struct YourICloudCard: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Card(title: "Your iCloud",
             subtitle: "Type the figures from System Settings → Apple Account → iCloud (in GB) to compare them with what Reclaim measured.") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    Text("")
                    Text("Apple says").font(.caption).foregroundStyle(.secondary)
                    Text("Reclaim measured").font(.caption).foregroundStyle(.secondary)
                    Text("").gridCellUnsizedAxes(.horizontal)
                }
                row("Photos", $model.appleFigures.photosGB, measured: model.photosBreakdown?.total.bytes,
                    note: "Originals and edits of your own library. Shared Albums aren't included\(model.photosBreakdown.map { " (\(bytes($0.sharedAlbums.bytes)) more)" } ?? "").")
                row("Messages", $model.appleFigures.messagesGB, measured: model.messagesBreakdown?.total.bytes,
                    note: "Attachments this Mac knows about, including ones not downloaded here. Message text isn't included.")
                row("Backups", $model.appleFigures.backupsGB, measured: nil, note: nil)
                row("Everything else", $model.appleFigures.otherGB, measured: nil, note: nil)
                Divider()
                GridRow {
                    Text("Plan").bold()
                    gbField($model.appleFigures.planGB)
                    if let used = usedGB, let plan = model.appleFigures.planGB, plan > 0 {
                        Text("\(used.formatted(.number.precision(.fractionLength(0)))) GB used of \(plan.formatted()) GB")
                            .foregroundStyle(used > plan * 0.9 ? .orange : .secondary)
                    } else {
                        Text("")
                    }
                    Text("")
                }
            }
        }
    }

    private var usedGB: Double? {
        let f = model.appleFigures
        let parts = [f.photosGB, f.messagesGB, f.backupsGB, f.otherGB].compactMap { $0 }
        return parts.isEmpty ? nil : parts.reduce(0, +)
    }

    @ViewBuilder
    private func row(_ name: String, _ apple: Binding<Double?>, measured: Int64?, note: String?) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name).bold()
            gbField(apple)
            Text(measured.map(bytes) ?? (note == nil ? "—" : "not measured yet"))
                .monospacedDigit()
                .foregroundStyle(measured == nil ? .secondary : .primary)
            VStack(alignment: .leading, spacing: 2) {
                if let measured, let a = apple.wrappedValue, a > 0 {
                    let diff = (gb(measured) - a) / a
                    Text(abs(diff) <= 0.10 ? "Within \(Int((abs(diff) * 100).rounded()))% of Apple's figure"
                                           : "\(diff > 0 ? "+" : "")\(Int((diff * 100).rounded()))% vs Apple's figure")
                        .foregroundStyle(abs(diff) <= 0.10 ? .green : .orange)
                }
                if let note { Text(note).foregroundStyle(.secondary) }
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func gbField(_ value: Binding<Double?>) -> some View {
        TextField("GB", value: value, format: .number)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 90)
    }
}

/// Ways to get space back, ranked by estimate.
struct LeversCard: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        Card(title: "Where you could get space back",
             subtitle: "Conservative estimates. They overlap (one item can count in two rows), so don't add them up. Nothing happens from here: each one becomes a feature with its own review step.") {
            if model.levers.allSatisfy({ $0.estimatedBytes == 0 }) {
                if model.photosScan.isRunning || model.messagesScan.isRunning {
                    HStack { ProgressView().controlSize(.small); Text("Measuring…").foregroundStyle(.secondary) }
                } else {
                    Text("Nothing measured yet. Allow Photos or Full Disk Access to start.").foregroundStyle(.secondary)
                }
            } else {
                let top = model.levers.map(\.estimatedBytes).max() ?? 1
                VStack(spacing: 0) {
                    ForEach(model.levers.filter { $0.estimatedBytes > 0 }) { lever in
                        LeverRow(lever: lever, fraction: Double(lever.estimatedBytes) / Double(max(top, 1)))
                        Divider()
                    }
                }
            }
        }
    }
}

struct LeverRow: View {
    let lever: Lever
    let fraction: Double
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lever.title).font(.headline)
                    Text("\(lever.candidateCount.formatted()) items · \(bytes(lever.candidateBytes)) today")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("~\(bytes(lever.estimatedBytes))").font(.title3.bold().monospacedDigit())
            }
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 3)
                    .fill((lever.kind == .nonDestructive ? Color.green : Color.orange).gradient)
                    .frame(width: max(2, geo.size.width * fraction))
            }
            .frame(height: 6)
            HStack(spacing: 8) {
                Text(lever.kind == .nonDestructive ? "Keeps every item" : "You choose what to delete")
                    .font(.caption2.bold())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((lever.kind == .nonDestructive ? Color.green : Color.orange).opacity(0.15), in: Capsule())
                if lever.deletesTexts {
                    Text("Deletes texts too")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.red.opacity(0.15), in: Capsule())
                }
                Text("Planned for \(lever.milestone)").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button(expanded ? "Hide details" : "How this is estimated") { withAnimation { expanded.toggle() } }
                    .buttonStyle(.link).font(.caption)
            }
            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lever.formula)
                    ForEach(lever.excluded.sorted { $0.value.bytes > $1.value.bytes }, id: \.key) { reason, ex in
                        Text("Left out — \(reason): \(ex.count.formatted()) items, \(bytes(ex.bytes))")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }
}
