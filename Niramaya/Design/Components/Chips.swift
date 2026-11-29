import SwiftUI

/// Red and amber only ever mean clinical severity. Always an icon plus a word.
enum Severity: String {
    case stop, check, info, fine, notChecked

    /// The fill of the chip and of the notice mark. Blue is information, green is fine,
    /// and "not checked" is never filled.
    var fill: Color {
        switch self {
        case .stop: .clear
        case .check: NirColor.amber
        case .info: NirColor.blue
        case .fine: NirColor.green
        case .notChecked: .clear
        }
    }
    var markFill: Color { self == .stop ? NirColor.alert : fill }
    var icon: String { switch self { case .stop: "exclamationmark.octagon.fill"; case .check: "exclamationmark.triangle.fill"; case .info: "info.circle.fill"; case .fine: "checkmark.circle.fill"; case .notChecked: "minus.circle" } }
    var mark: String { switch self { case .stop: "exclamationmark"; case .check: "exclamationmark"; case .info: "info"; case .fine: "checkmark"; case .notChecked: "minus" } }
    var labelKey: LocalizedStringKey { switch self { case .stop: "severity.stop"; case .check: "severity.check"; case .info: "severity.info"; case .fine: "severity.fine"; case .notChecked: "severity.not_checked" } }
}

/// Draft, Confirmed, Unknown. Unknown is never green and never shown as OK.
enum ChipState {
    case draft, confirmed, unknown
    init(_ raw: String?) { switch raw { case "confirmed": self = .confirmed; case "draft": self = .draft; default: self = .unknown } }
}

/// The pill every status wears: 26 high, Geist 600 13, an icon and a word.
private struct StatusPill: View {
    let text: Text
    let icon: String
    var fill: Color = .clear
    var ink: Color = NirColor.ink
    var dashed: Color?
    var ring: Color?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 10, weight: .heavy)).accessibilityHidden(true)
            text.font(.ui(13, .uiStrong, relativeTo: .footnote)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(fill, in: Capsule())
        .overlay {
            if let dashed { Capsule().strokeBorder(dashed, style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
            if let ring { Capsule().strokeBorder(ring, lineWidth: 1) }
        }
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: typeSize.isAccessibilitySize)
    }
}

/// Draft (dashed ink, pencil), Confirmed (solid accent, check), Unknown (dashed grey, a dash). Words always present.
struct StateChip: View {
    let state: ChipState
    var text: LocalizedStringKey?
    init(_ state: ChipState, _ text: LocalizedStringKey? = nil) { self.state = state; self.text = text }
    init(raw: String?, _ text: LocalizedStringKey? = nil) { self.state = ChipState(raw); self.text = text }
    var body: some View {
        switch state {
        case .draft: StatusPill(text: Text(text ?? "state.draft"), icon: "pencil", ink: NirColor.ink, dashed: NirColor.ink)
        case .confirmed: StatusPill(text: Text(text ?? "state.confirmed"), icon: "checkmark", fill: NirColor.accent, ink: NirColor.onAccent)
        case .unknown: StatusPill(text: Text(text ?? "state.unknown"), icon: "minus", ink: NirColor.dim2, dashed: NirColor.dim)
        }
    }
}

struct SeverityChip: View {
    let severity: Severity
    var text: LocalizedStringKey?
    var body: some View {
        switch severity {
        case .stop: StatusPill(text: Text(text ?? severity.labelKey), icon: severity.icon, ink: NirColor.alert, ring: NirColor.alert)
        case .notChecked: StatusPill(text: Text(text ?? severity.labelKey), icon: severity.icon, ink: NirColor.dim2, dashed: NirColor.dim)
        default: StatusPill(text: Text(text ?? severity.labelKey), icon: severity.icon, fill: severity.fill, ink: NirColor.onField)
        }
    }
}

/// A plain label pill (a kind, a source type): wash fill, ink letters.
struct TagChip: View {
    let text: Text
    var icon: String?
    var body: some View {
        StatusPill(text: text, icon: icon ?? "circle.fill", fill: NirColor.wash)
            .opacity(1)
    }
}

/// Where a claim came from. Tap to open the record line.
struct SourceChip: View {
    let text: String
    var number: Int?
    var action: (() -> Void)?
    var body: some View {
        Button { Haptic.selection(); action?() } label: {
            HStack(spacing: 8) {
                if let number {
                    Text(verbatim: "\(number)").font(.figure(12.5, relativeTo: .footnote)).foregroundStyle(NirColor.onAccent)
                        .frame(width: 24, height: 24)  .background(NirColor.pine, in: Circle())
                } else { Image(systemName: "doc.text").font(.system(size: 12, weight: .semibold)) }
                Text(verbatim: text).font(.ui(13.5, .uiMedium, relativeTo: .footnote)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(NirColor.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: NirSpace.tapTarget)
            .background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.sm, style: .continuous))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.kitPress)
        .accessibilityLabel(Text("source.label")).accessibilityValue(Text(verbatim: text))
    }
}

/// A clinical banner. Amber is a colour field (loud, because it asks for an answer); red is an alert ring.
struct SeverityBanner<Trailing: View>: View {
    let severity: Severity
    var title: Text
    var message: Text?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        content
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var content: some View {
        let inner = HStack(alignment: .top, spacing: NirSpace.x12) {
            Image(systemName: severity.icon).font(.system(size: 20, weight: .semibold)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(severity.labelKey).nirType(NirType.dataCaption)
                title.font(.ui(16, .uiStrong, relativeTo: .body)).fixedSize(horizontal: false, vertical: true)
                if let message { message.font(.ui(14, relativeTo: .subheadline)).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            trailing
        }
        switch severity {
        case .check, .info, .fine:
            ColorField(severity.fill, padding: NirSpace.x14) { inner }
        case .stop:
            inner.foregroundStyle(NirColor.alert)
                .padding(NirSpace.x14).frame(maxWidth: .infinity, alignment: .leading)
                .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.alert, lineWidth: 1.5))
        case .notChecked:
            inner.foregroundStyle(NirColor.dim2)
                .padding(NirSpace.x14).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
        }
    }
}

extension SeverityBanner where Trailing == EmptyView {
    init(_ severity: Severity, title: Text, message: Text? = nil) { self.init(severity: severity, title: title, message: message) { EmptyView() } }
}
