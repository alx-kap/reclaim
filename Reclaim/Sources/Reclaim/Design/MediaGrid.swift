import SwiftUI

/// A grid of photo/video tiles. Clicking a tile toggles its selection (when selectable) and
/// focuses it, so the inspector can show its details. From the keyboard, the arrow keys move
/// the focus and Space toggles the focused tile (or previews it when nothing is selectable).
struct MediaGrid<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    @Binding var selection: Set<Item.ID>
    @Binding var focus: Item.ID?
    var isSelectable = true
    var minTileWidth: CGFloat = 168
    var onPreview: (Item) -> Void = { _ in }
    @ViewBuilder var tile: (Item, _ isSelected: Bool) -> Tile
    @State private var width: CGFloat = 0

    private let spacing: CGFloat = 18

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minTileWidth), spacing: spacing, alignment: .top)],
                  alignment: .leading, spacing: 22) {
            ForEach(items) { item in
                let isSelected = selection.contains(item.id)
                Button {
                    focus = item.id
                    toggle(item)
                } label: {
                    tile(item, isSelected)
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    if !isSelectable { onPreview(item) }
                })
                .background {
                    // The tile the inspector shows, like a selection in Finder.
                    RoundedRectangle(cornerRadius: DS.Radius.tile + 4).fill(Color.accentColor.opacity(0.14))
                        .padding(-6)
                        .opacity(focus == item.id ? 1 : 0)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .space]) { press in
            guard !items.isEmpty else { return .ignored }
            let index = items.firstIndex { $0.id == focus }
            if press.key == .space {
                guard let index else { return .ignored }
                if isSelectable { toggle(items[index]) } else { onPreview(items[index]) }
                return .handled
            }
            let columns = max(1, Int((width + spacing) / (minTileWidth + spacing)))
            let step = switch press.key {
            case .leftArrow: -1
            case .rightArrow: 1
            case .upArrow: -columns
            default: columns
            }
            let next = index.map { min(max($0 + step, 0), items.count - 1) } ?? 0
            focus = items[next].id
            return .handled
        }
    }

    private func toggle(_ item: Item) {
        guard isSelectable else { return }
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }
}

/// What a tile shows over its thumbnail while a job works on it.
enum MediaTileStatus: Equatable { case idle, working(String), done(String) }

struct MediaTile<Thumbnail: View>: View {
    typealias Status = MediaTileStatus

    let title: String
    var subtitle: String?
    var duration: String?
    var isFavorite = false
    var isSelected = false
    var showsCheck = true
    var status: Status = .idle
    var aspectRatio: CGFloat = 16 / 10
    @ViewBuilder var thumbnail: Thumbnail

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(DS.Color.fill)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .overlay { thumbnail }
                .overlay { statusOverlay }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.tile))
                .overlay {
                    RoundedRectangle(cornerRadius: DS.Radius.tile)
                        .strokeBorder(Color.accentColor, lineWidth: 3)
                        .opacity(isSelected ? 1 : 0)
                }
                .overlay(alignment: .topLeading) { if showsCheck { check.padding(DS.Space.s) } }
                .overlay(alignment: .topTrailing) {
                    if isFavorite {
                        Image(systemName: "heart.fill").font(.system(size: 15)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.3), radius: 2).padding(10)
                            .accessibilityLabel("Favorite")
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let duration {
                        Text(duration).font(DS.Font.badge.monospacedDigit())
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .glassCapsule()
                            .padding(DS.Space.s)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: isSelected)
                .animation(.easeOut(duration: 0.25), value: status)

            Text(title).font(.system(size: 14, weight: .medium)).lineLimit(1).padding(.horizontal, 2)
            if let subtitle {
                Text(subtitle).font(.system(size: 14)).foregroundStyle(DS.Color.secondaryText)
                    .lineLimit(1).padding(.horizontal, 2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var check: some View {
        Circle()
            .fill(isSelected ? Color.accentColor : Color.black.opacity(0.18))
            .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
            .overlay {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white)
                    .opacity(isSelected ? 1 : 0)
            }
            .frame(width: 24, height: 24)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var statusOverlay: some View {
        switch status {
        case .idle:
            EmptyView()
        case .working(let text):
            ZStack {
                Rectangle().fill(.background.opacity(0.6))
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(text).font(.system(size: 14, weight: .semibold)) }
            }
        case .done(let text):
            Text(text).font(DS.Font.badge).foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(DS.Color.freed, in: RoundedRectangle(cornerRadius: 6))
                .padding(DS.Space.s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }
}
