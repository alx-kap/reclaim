import SwiftUI
import ReclaimCore

/// The Make Videos Smaller queue, in a popover on the action bar: the current video, then the
/// waiting ones in order. Drag to reorder; the x takes a video out.
struct QueueList: View {
    let model: VideosModel

    private let rowHeight: CGFloat = 60
    /// What a plain List adds on each side of its rows; the current video lines up with them.
    private let listInset: CGFloat = 8

    var body: some View {
        let waiting = model.queue.waiting
        VStack(alignment: .leading, spacing: 0) {
            if let id = model.queue.current {
                QueueRow(model: model, id: id)
                    .frame(height: rowHeight)
                    .padding(.horizontal, DS.Space.l + listInset)
                if !waiting.isEmpty { Divider() }
            }
            if !waiting.isEmpty {
                List {
                    ForEach(waiting, id: \.self) { id in
                        QueueRow(model: model, id: id)
                            .frame(height: rowHeight)
                            .listRowInsets(EdgeInsets(top: 0, leading: DS.Space.l, bottom: 0, trailing: DS.Space.l))
                            .listRowSeparator(.hidden)
                            .contextMenu {
                                Button("Move to Top") { withAnimation(.snappy) { model.moveToFront(id) } }
                                    .disabled(id == waiting.first)
                                Button("Remove from Queue") { model.cancel(id) }
                            }
                            .accessibilityAction(named: "Move to Top") { model.moveToFront(id) }
                    }
                    .onMove { model.moveWaiting(from: $0, to: $1) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, rowHeight)
                .frame(height: min(CGFloat(waiting.count), 6.5) * rowHeight)
            }
        }
        .padding(.vertical, DS.Space.s)
        .frame(width: 380)
        .animation(.snappy, value: model.queue)
    }
}

private struct QueueRow: View {
    let model: VideosModel
    let id: String

    var body: some View {
        let video = model.video(id), status = model.status(of: id)
        HStack(spacing: DS.Space.m) {
            Thumbnail(id: id, pixels: 160)
                .frame(width: 64, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.control))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(video.map { $0.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? $0.filename } ?? "Video")
                    .font(DS.Font.bodyStrong).lineLimit(1)
                Text(detail(video, status)).font(DS.Font.label).foregroundStyle(DS.Color.secondaryText)
                    .monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: DS.Space.s)
            if case .working(_, let fraction) = status {
                ProgressRing(fraction: fraction).frame(width: 18, height: 18).accessibilityHidden(true)
            }
            if status == .cancelling {
                ProgressView().controlSize(.small)
            } else {
                Button { model.cancel(id) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 16)) }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help(isCurrent ? "Cancel" : "Remove from Queue")
                    .accessibilityLabel(isCurrent ? "Cancel" : "Remove from Queue")
            }
        }
    }

    private var isCurrent: Bool { model.queue.current == id }

    private func detail(_ video: VideoCandidate?, _ status: VideosModel.Status) -> String {
        switch status {
        case .working(let phase, let fraction): return phaseTitle(phase, fraction)
        case .cancelling: return "Cancelling"
        default:
            guard let video else { return "Waiting" }
            guard let after = model.after(video) else { return DS.size(video.bytes) }
            return "\(DS.size(video.bytes)) · saves about \(DS.size(max(0, video.bytes - after)))"
        }
    }
}
