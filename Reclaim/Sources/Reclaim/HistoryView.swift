import Charts
import SwiftUI
import ReclaimCore

/// History: what Reclaim has freed, and Apple's iCloud figures over time.
struct HistoryView: View {
    @Environment(AuditModel.self) private var model
    @Environment(AppNavigation.self) private var nav
    @Environment(VideosModel.self) private var videos
    @Environment(MessagesCleanupModel.self) private var cleanup
    @Environment(SimilarModel.self) private var similar
    @Environment(ClutterModel.self) private var clutter

    var body: some View {
        let messagesDeleted = model.messagesDeletedBytes(gone: cleanup.gone)
        let total = videos.totalSaved + similar.totalFreed + clutter.totalFreed + messagesDeleted
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("History").font(DS.Font.title).accessibilityAddTraits(.isHeader)
                    HeroNumber(value: DS.size(total), label: "freed so far", style: .inline,
                               tint: total > 0 ? DS.Color.freed : .primary)
                }

                if !videos.history.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        SectionHeader("Videos Made Smaller")
                        GroupedRows {
                            ForEach(Array(videos.history.enumerated()), id: \.element.id) { i, day in
                                if i > 0 { GroupDivider(inset: 70) }
                                HistoryRow(symbol: "video", tint: DS.Color.photos,
                                           title: "Made \(day.count) video\(day.count == 1 ? "" : "s") smaller",
                                           detail: videoDetail(day), amount: DS.size(day.savedBytes), isFreed: true)
                            }
                        }
                    }
                }

                if !similar.history.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        SectionHeader("Similar Photos Removed")
                        GroupedRows {
                            ForEach(Array(similar.history.enumerated()), id: \.element.id) { i, day in
                                if i > 0 { GroupDivider(inset: 70) }
                                HistoryRow(symbol: "square.on.square", tint: DS.Color.livePhotos,
                                           title: "Removed \(day.count) extra shot\(day.count == 1 ? "" : "s")",
                                           detail: videoDetail(day).replacingOccurrences(of: "originals", with: "they're"),
                                           amount: DS.size(day.savedBytes), isFreed: true)
                            }
                        }
                    }
                }

                if !clutter.history.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        SectionHeader("Clutter Deleted")
                        GroupedRows {
                            ForEach(Array(clutter.history.enumerated()), id: \.element.id) { i, day in
                                if i > 0 { GroupDivider(inset: 70) }
                                HistoryRow(symbol: "tray.full", tint: DS.Color.other,
                                           title: "Deleted \(day.count) item\(day.count == 1 ? "" : "s")",
                                           detail: videoDetail(day).replacingOccurrences(of: "originals", with: "they're"),
                                           amount: DS.size(day.savedBytes), isFreed: true)
                            }
                        }
                    }
                }

                if let baseline = model.savingsBaseline {
                    let waiting = (model.icloudReadings.dropBytes ?? 0) <= 0 && messagesDeleted > 0
                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        SectionHeader("Messages")
                        GroupedRows {
                            HistoryRow(symbol: "message", tint: DS.Color.messages, title: "Deleted from Messages",
                                       detail: "Since \(baseline.takenAt.formatted(date: .abbreviated, time: .omitted)) · in Storage settings",
                                       amount: DS.size(messagesDeleted), isFreed: !waiting) {
                                if waiting {
                                    StatusTag(text: "Waiting for iCloud", kind: .pending)
                                        .help("iCloud can take days to weeks to show deletions. Add a reading when Apple's figure changes.")
                                }
                            }
                        }
                    }
                }

                ReadingsSection()
            }
            .padding(.horizontal, DS.Space.page).padding(.vertical, DS.Space.xxl)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { videos.refresh(); similar.refreshAllowed(); clutter.refreshAllowed() }
    }

    private func videoDetail(_ day: ReplaceHistory.Day) -> String {
        let date = day.day.formatted(date: .abbreviated, time: .omitted)
        let until = Calendar.current.date(byAdding: .day, value: 30, to: day.lastRemoved) ?? day.lastRemoved
        guard until > Date() else { return date }
        return "\(date) · originals in Recently Deleted until \(until.formatted(date: .abbreviated, time: .omitted))"
    }
}

private struct HistoryRow<Accessory: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let amount: String
    var isFreed: Bool
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 9).fill(tint).frame(width: 36, height: 36)
                .overlay { Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(.white) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .medium))
                Text(detail).font(.system(size: 14)).foregroundStyle(DS.Color.secondaryText)
            }
            Spacer(minLength: DS.Space.l)
            accessory
            Text(amount).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                .foregroundStyle(isFreed ? DS.Color.freed : Color.primary)
                .frame(minWidth: 80, alignment: .trailing)
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

extension HistoryRow where Accessory == EmptyView {
    init(symbol: String, tint: Color, title: String, detail: String, amount: String, isFreed: Bool) {
        self.init(symbol: symbol, tint: tint, title: title, detail: detail, amount: amount, isFreed: isFreed) { EmptyView() }
    }
}

/// iCloud free space as Reclaim noted it each day it ran (no typing).
private struct ReadingsSection: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        let entries = model.freeSpaceLog.entries
        VStack(alignment: .leading, spacing: DS.Space.m) {
            SectionHeader(title: "iCloud Free Space") { EmptyView() }
            if entries.count > 1 {
                Chart(entries) { e in
                    LineMark(x: .value("Date", e.date), y: .value("Free (GB)", Double(e.freeBytes) / 1e9))
                        .foregroundStyle(DS.Color.freed)
                    PointMark(x: .value("Date", e.date), y: .value("Free (GB)", Double(e.freeBytes) / 1e9))
                        .foregroundStyle(DS.Color.freed)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis { AxisMarks { _ in AxisGridLine(); AxisValueLabel().font(DS.Font.label) } }
                .chartXAxis { AxisMarks { _ in AxisValueLabel().font(DS.Font.label) } }
                .chartYAxisLabel { Text("Free (GB)").font(DS.Font.label) }
                .frame(height: 180)
            }
            if entries.isEmpty {
                Text("Reclaim notes this each day it runs").font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
            } else {
                GroupedRows {
                    ForEach(Array(entries.reversed().enumerated()), id: \.element.id) { i, e in
                        if i > 0 { GroupDivider() }
                        HStack {
                            Text(e.date.formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text("\(DS.size(e.freeBytes)) free").monospacedDigit()
                        }
                        .font(DS.Font.body)
                        .padding(.horizontal, DS.Space.l).padding(.vertical, 10)
                    }
                }
            }
        }
    }
}
