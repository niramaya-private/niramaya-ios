import SwiftUI

/// A word in a small rectangle for a state that is not machine output: a request waiting (dashed), a request the doctor
/// approved or an appointment confirmed (solid), something closed (outline), something that never happened (quiet dash).
/// Draft and Confirmed for machine or patient entered data stay `StateChip`. Words always present, never colour alone.
struct StatusTag: View {
    enum Style { case dashed, solid, outline, quiet }
    let text: String
    var style: Style = .outline
    @Environment(\.dynamicTypeSize) private var typeSize

    init(verbatim text: String, _ style: Style = .outline) { self.text = text; self.style = style }
    init(key: String, _ style: Style = .outline) { self.text = L.t(key); self.style = style }

    var body: some View {
        HStack(spacing: 5) {
            switch style {
            case .solid: Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy))
            case .dashed: Image(systemName: "pencil").font(.system(size: 10, weight: .heavy))
            case .quiet: Image(systemName: "minus").font(.system(size: 10, weight: .heavy))
            case .outline: EmptyView()
            }
            Text(verbatim: text).font(.ui(13, .uiStrong, relativeTo: .footnote)).lineLimit(typeSize.isAccessibilitySize ? 4 : 2).multilineTextAlignment(.leading)
        }
        .foregroundStyle(style == .solid ? NirColor.onAccent : (style == .quiet ? NirColor.dim2 : NirColor.ink))
        .padding(.horizontal, 8).frame(minHeight: 24)
        .background(style == .solid ? NirColor.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            switch style {
            case .dashed: RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NirColor.ink, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            case .quiet: RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            case .outline: RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NirColor.line, lineWidth: 1)
            case .solid: EmptyView()
            }
        }
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// A multi line text field with the same label and surface as `Field`.
struct MultilineField: View {
    var label: LocalizedStringKey
    @Binding var text: String
    var limit: Int?
    var minHeight: CGFloat = 96
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.ui(13.5, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink).accessibilityHidden(true)
            TextEditor(text: $text)
                .font(.ui(17)).foregroundStyle(NirColor.ink).tint(NirColor.ink)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .frame(minHeight: minHeight)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(focused ? NirColor.ink : NirColor.line, lineWidth: focused ? 2 : 1))
                .accessibilityLabel(Text(label))
                .onChange(of: text) { _, new in if let limit, new.count > limit { text = String(new.prefix(limit)) } }
        }
    }
}
