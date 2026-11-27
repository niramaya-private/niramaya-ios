import SwiftUI

/// One hairline row of equal actions: a plain glyph over a short label, separated by vertical hairlines.
/// At accessibility text sizes the actions stack as rows so no word is squeezed.
struct ActionRow: View {
    struct Item: Identifiable {
        let icon: String
        let title: LocalizedStringKey
        var badge = 0
        var identifier = ""
        let action: () -> Void
        var id: String { identifier.isEmpty ? icon : identifier }
    }
    let items: [Item]
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Group {
            if size.isAccessibilitySize {
                RowGroup { ForEach(items) { i in Button { Haptic.selection(); i.action() } label: { ListRow(icon: i.icon, title: Text(i.title)) }.buttonStyle(.plain).accessibilityIdentifier(i.identifier) } }
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                        if n > 0 { Rectangle().fill(NirColor.rule).frame(width: 1) }
                        Button { Haptic.selection(); i.action() } label: {
                            VStack(spacing: 6) {
                                Image(systemName: i.icon).font(.system(size: 20, weight: .regular)).foregroundStyle(NirColor.dim2).frame(height: 24).accessibilityHidden(true)
                                Text(i.title).font(.ui(13, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.ink).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 72).padding(.horizontal, 2)
                            .overlay(alignment: .topTrailing) {
                                if i.badge > 0 { Circle().fill(NirColor.accent).frame(width: 8, height: 8).padding(10).accessibilityHidden(true) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.kitPress)
                        .accessibilityValue(i.badge > 0 ? Text(verbatim: "\(i.badge)") : Text(verbatim: ""))
                        .accessibilityIdentifier(i.identifier)
                    }
                }
                .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
            }
        }
    }
}

/// The server said the desk device checked this person in. The appointment stays booked.
struct CheckedInTag: View {
    var body: some View {
        Label { Text("appt.checked_in_state").font(.ui(13, .uiStrong, relativeTo: .footnote)) } icon: { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            .foregroundStyle(NirColor.accent)
    }
}

/// Days of figures in one line: a value over a short label, no fill. A nil value is a dash. Today's label is ink.
struct FigureStrip: View {
    struct Cell: Identifiable { let id: Date; let value: String?; let label: String; let today: Bool; let a11y: String }
    let cells: [Cell]
    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(cells) { c in
                VStack(spacing: 6) {
                    Text(verbatim: c.value ?? "\u{2013}").font(.figure(15, relativeTo: .subheadline)).foregroundStyle(c.value == nil ? NirColor.dim : NirColor.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Rectangle().fill(c.today ? NirColor.accent : NirColor.rule).frame(height: 2)
                    Text(verbatim: c.label).font(.ui(12, c.today ? .uiStrong : .ui, relativeTo: .caption)).foregroundStyle(c.today ? NirColor.ink : NirColor.dim2).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: c.a11y))
                .accessibilityValue(c.value.map { Text(verbatim: $0) } ?? Text("state.unknown"))
            }
        }
    }
}
