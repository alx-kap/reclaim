import SwiftUI

/// Rows in one rounded, outlined box, like System Settings. Put `GroupDivider()` between rows.
struct GroupedRows<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(DS.Color.groupBackground)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.group))
            .overlay { RoundedRectangle(cornerRadius: DS.Radius.group).strokeBorder(DS.Color.separator) }
    }
}

struct GroupDivider: View {
    var inset: CGFloat = 0
    var body: some View { Divider().padding(.leading, inset) }
}

/// A job on Home: icon, what it does, how much it frees, and Start. The whole row is clickable.
struct JobRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let amount: String
    var isRecommended = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Space.l) {
                RoundedRectangle(cornerRadius: 11).fill(tint)
                    .frame(width: 48, height: 48)
                    .overlay { Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(.white) }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 18, weight: .semibold))
                    Text(detail).font(DS.Font.body).foregroundStyle(DS.Color.secondaryText)
                }
                Spacer(minLength: DS.Space.l)
                Text(amount).font(.system(size: 22, weight: .semibold)).monospacedDigit()
                Text("Start").font(DS.Font.bodyStrong)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .foregroundStyle(isRecommended ? Color.white : Color.primary)
                    .background(isRecommended ? Color.accentColor : DS.Color.track, in: Capsule())
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .contentShape(Rectangle())
            .background(hovering ? DS.Color.hover : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(title), \(amount)")
        .accessibilityHint(detail)
    }
}

/// One step of a guided task: a number (a check once done), what to do, and its button.
struct StepRow<Accessory: View>: View {
    let number: Int
    let title: String
    var isDone = false
    var isCurrent = false
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: DS.Space.l) {
            Circle().fill(isDone ? DS.Color.freed : isCurrent ? Color.accentColor : Color.gray)
                .frame(width: 30, height: 30)
                .overlay {
                    if isDone { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)) }
                    else { Text("\(number)").font(.system(size: 15, weight: .bold)) }
                }
                .foregroundStyle(.white)
                .accessibilityHidden(true)
            Text(title).font(DS.Font.rowTitle)
                .accessibilityLabel("Step \(number)\(isDone ? ", done" : ""): \(title)")
            Spacer(minLength: DS.Space.l)
            accessory
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .accessibilityElement(children: .contain)
    }
}
