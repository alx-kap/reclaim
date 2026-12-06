import Charts
import SwiftUI

/// The top of a "Your Storage" screen: title and the total.
struct StorageHeader: View {
    let title: String
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(DS.Font.title).accessibilityAddTraits(.isHeader)
            HeroNumber(value: value, label: label, style: .inline)
        }
    }
}

/// A plain table of names, item counts and sizes, largest first.
struct TypeTable: View {
    struct Row: Identifiable {
        let name: String
        let count: Int
        let bytes: Int64
        var note: String?
        var id: String { name }
    }

    let rows: [Row]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: DS.Space.l, verticalSpacing: 0) {
            GridRow {
                Text("Type")
                Text("Items").gridColumnAlignment(.trailing)
                Text("Size").gridColumnAlignment(.trailing)
            }
            .font(DS.Font.label).foregroundStyle(DS.Color.secondaryText)
            .padding(.bottom, DS.Space.s)
            Divider()
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                if i > 0 { Divider().opacity(0.6) }
                GridRow {
                    Text(r.name).foregroundStyle(r.note == nil ? Color.primary : DS.Color.secondaryText)
                        .help(r.note ?? "")
                    Text(r.count.formatted()).foregroundStyle(DS.Color.secondaryText)
                    Text(DS.size(r.bytes))
                }
                .padding(.vertical, 9)
            }
        }
        .font(DS.Font.body).monospacedDigit()
    }
}

/// Bytes per year as bars; the biggest year stands out. Sparse early years (an old scan dated
/// 1947, say) are folded into one "Earlier" bar so the labels stay readable.
struct YearChart: View {
    let years: [(year: Int, bytes: Int64)]
    var color: Color = DS.Color.photos
    var height: CGFloat = 240

    private struct Bar: Identifiable { let label: String; let bytes: Int64; var id: String { label } }

    private var bars: [Bar] {
        let sorted = years.sorted { $0.year < $1.year }
        let threshold = (sorted.map(\.bytes).max() ?? 0) / 100
        guard let first = sorted.firstIndex(where: { $0.bytes >= threshold }) else { return [] }
        var out: [Bar] = []
        let earlier = sorted[..<first].reduce(Int64(0)) { $0 + $1.bytes }
        if earlier > 0 { out.append(Bar(label: "<’" + String(sorted[first].year).suffix(2), bytes: earlier)) }
        out += sorted[first...].map { Bar(label: String($0.year), bytes: $0.bytes) }
        return out
    }

    var body: some View {
        let bars = bars
        let top = bars.map(\.bytes).max() ?? 0
        Chart(bars) { b in
            BarMark(x: .value("Year", b.label), y: .value("GB", Double(b.bytes) / 1_000_000_000))
                .foregroundStyle(b.bytes == top ? color : color.opacity(0.45))
                .cornerRadius(3)
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel { if let l = value.as(String.self) { Text(l.hasPrefix("<") ? l : "’" + l.suffix(2)).font(DS.Font.label) } }
            }
        }
        .chartYAxis { AxisMarks { _ in AxisGridLine(); AxisValueLabel().font(DS.Font.label) } }
        .chartYAxisLabel { Text("GB").font(DS.Font.label) }
        .frame(height: height)
        .accessibilityLabel("Storage by year")
    }
}
