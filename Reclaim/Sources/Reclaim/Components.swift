import SwiftUI
import ReclaimCore

func bytes(_ b: Int64) -> String { ByteFormat.string(b) }

/// GB as Apple shows it (decimal).
func gb(_ b: Int64) -> Double { Double(b) / 1_000_000_000 }

struct Card<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold())
                if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold().monospacedDigit())
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// A labelled horizontal bar, `fraction` of the full width.
struct SizeBarRow: View {
    let label: String
    let value: Int64
    let count: Int?
    let fraction: Double
    var tint: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label)
                Spacer()
                if let count { Text("\(count.formatted()) items").foregroundStyle(.secondary) }
                Text(bytes(value)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
            }
            .font(.callout)
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 3).fill(tint.gradient)
                    .frame(width: max(2, geo.size.width * fraction))
            }
            .frame(height: 6)
        }
    }
}

/// Shown where a section needs a permission it doesn't have.
struct PermissionNeeded: View {
    let title: String
    let message: String
    let button: String
    let action: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "lock")
        } description: {
            Text(message)
        } actions: {
            Button(button, action: action)
        }
    }
}

/// A fixed-width detail column on the trailing edge, with a close button. Used instead of
/// `.inspector`, which got squeezed to a sliver next to the Messages table (2026-12-03).
struct DetailColumn<Main: View, Detail: View>: View {
    let isPresented: Bool
    let close: () -> Void
    @ViewBuilder var main: Main
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 0) {
            main.frame(maxWidth: .infinity)
            if isPresented {
                Divider()
                detail
                    .frame(width: 340)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .overlay(alignment: .topTrailing) {
                        Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3) }
                            .buttonStyle(.plain).foregroundStyle(.secondary).padding(10)
                            .keyboardShortcut(.cancelAction)
                            .help("Close")
                    }
            }
        }
    }
}
