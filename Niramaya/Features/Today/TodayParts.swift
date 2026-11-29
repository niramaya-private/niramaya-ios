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
                HStack(spacing: 10) {
                    ForEach(items) { i in
                        Button { Haptic.selection(); i.action() } label: {
                            VStack(spacing: 8) {
                                Image(systemName: i.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(NirColor.accent)
                                    .frame(width: 40, height: 40).background(NirColor.mintSoft, in: Circle()).accessibilityHidden(true)
                                Text(i.title).font(.ui(12.5, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.ink).lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 88).padding(.horizontal, 2).padding(.vertical, 8)
                            .nirLayered(radius: NirRadius.panel)
                            .overlay(alignment: .topTrailing) {
                                if i.badge > 0 { Circle().fill(NirColor.accent).frame(width: 9, height: 9).padding(10).accessibilityHidden(true) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.kitPress)
                        .accessibilityValue(i.badge > 0 ? Text(verbatim: "\(i.badge)") : Text(verbatim: ""))
                        .accessibilityIdentifier(i.identifier)
                    }
                }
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
