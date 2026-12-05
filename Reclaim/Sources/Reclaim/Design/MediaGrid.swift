import SwiftUI

/// A grid of photo/video tiles. Clicking a tile toggles its selection (when selectable) and
/// focuses it, so the inspector can show its details. Space previews the focused tile.
struct MediaGrid<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    @Binding var selection: Set<Item.ID>
    @Binding var focus: Item.ID?
    var isSelectable = true
    var minTileWidth: CGFloat = 168
    var onPreview: (Item) -> Void = { _ in }
    @ViewBuilder var tile: (Item, _ isSelected: Bool) -> Tile

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minTileWidth), spacing: 18, alignment: .top)],
                  alignment: .leading, spacing: 22) {
            ForEach(items) { item in
                let isSelected = selection.contains(item.id)
                Button {
                    focus = item.id
                    guard isSelectable else { return }
                    if isSelected { selection.remove(item.id) } else { selection.insert(item.id) }
                } label: {
                    tile(item, isSelected)
                }
                .buttonStyle(.plain)
                .background {
                    // The tile the inspector shows, like a selection in Finder.
                    RoundedRectangle(cornerRadius: DS.Radius.tile + 4).fill(Color.accentColor.opacity(0.14))
                        .padding(-6)
                        .opacity(focus == item.id ? 1 : 0)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .onKeyPress(.space) {
            guard let focus, let item = items.first(where: { $0.id == focus }) else { return .ignored }
            onPreview(item)
            return .handled
        }
    }
}

/// One photo or video in a `MediaGrid`: thumbnail, selection check, badges, a title (usually
/// the date) and a subtitle (usually what it saves).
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
                        Text(duration).font(DS.Font.badge.monospacedDigit()).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 6))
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
