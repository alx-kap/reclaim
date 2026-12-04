import SwiftUI

/// One horizontal bar split into coloured parts, with a legend under it. With a `capacity`
/// the rest of the bar is free space ("iCloud: 617 GB of 2 TB"); without, the parts fill it.
struct StorageBar: View {
    struct Segment: Identifiable {
        let label: String
        let bytes: Int64
        let color: Color
        var id: String { label }
    }

    let segments: [Segment]
    var capacity: Int64?

    private var total: Int64 { max(capacity ?? segments.map(\.bytes).reduce(0, +), 1) }
    private var free: Int64? { capacity.map { max($0 - segments.map(\.bytes).reduce(0, +), 0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            GeometryReader { geo in
                let gaps = CGFloat(max(segments.count - 1, 0)) * 2
                let usable = max(geo.size.width - gaps, 0)
                HStack(spacing: 2) {
                    ForEach(segments) { s in
                        Rectangle().fill(s.color)
                            .frame(width: max(usable * CGFloat(s.bytes) / CGFloat(total), s.bytes > 0 ? 2 : 0))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 14)
            .background(DS.Color.track)
            .clipShape(Capsule())
            .accessibilityHidden(true)

            FlowLayout {
                ForEach(segments) { s in LegendItem(color: s.color, text: "\(s.label) \(DS.size(s.bytes))") }
                if let free { LegendItem(color: DS.Color.track, text: "Free \(DS.size(free))") }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
