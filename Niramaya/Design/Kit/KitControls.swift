import SwiftUI

// Buttons, pills, chips and tabs in the website's language: everything
// interactive is a pill, 44pt tall on a phone, Geist 600.

// MARK: - Buttons

/// The web's three button kinds.
///   primary    ink fill, cream text (`Button` primary)
///   secondary  surface fill, `line` outline, ink text (`Button` ghost)
///   quiet      a small wash capsule with ink text: the iOS bordered button.
///              Replaces the web's underlined link, which reads as a website
///              on a phone.
///   onField    ink fill on a colour field (a tile, a hero card)
struct KitButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet, destructive }
    var kind: Kind = .primary
    var compact = false
    var fullWidth = false

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        label(configuration)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(pressed && !reduceMotion && kind != .quiet ? 0.97 : 1)
            .opacity(pressed && kind == .quiet ? 0.6 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: NirMotion.press), value: pressed)
    }

    @ViewBuilder private func label(_ configuration: Configuration) -> some View {
        switch kind {
        case .quiet:
            configuration.label
                .font(.ui(14, .uiStrong, relativeTo: .subheadline))
                .foregroundStyle(NirColor.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(NirColor.wash, in: Capsule())
                .contentShape(Capsule())
                .frame(minHeight: 44)
        default:
            configuration.label
                .font(.ui(compact ? 14 : 15, .uiStrong, relativeTo: .body))
                .lineLimit(1)
                .foregroundStyle(foreground)
                .padding(.horizontal, compact ? 14 : 20)
                .frame(minHeight: compact ? 36 : 48)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(background, in: Capsule())
                .overlay {
                    if kind == .secondary { Capsule().strokeBorder(NirColor.line, lineWidth: 1) }
                    if kind == .destructive { Capsule().strokeBorder(NirColor.alert, lineWidth: 1) }
                }
                .contentShape(Capsule())
                .frame(minHeight: 44)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: NirColor.background
        case .secondary, .quiet: NirColor.ink
        case .destructive: NirColor.alert
        }
    }

    private var background: Color {
        switch kind {
        case .primary: NirColor.ink
        case .secondary: NirColor.surface
        case .quiet, .destructive: .clear
        }
    }
}

extension ButtonStyle where Self == KitButtonStyle {
    static var kitPrimary: KitButtonStyle { KitButtonStyle(kind: .primary) }
    static var kitSecondary: KitButtonStyle { KitButtonStyle(kind: .secondary) }
    static var kitQuiet: KitButtonStyle { KitButtonStyle(kind: .quiet) }
    static var kitDestructive: KitButtonStyle { KitButtonStyle(kind: .destructive) }
    static func kit(_ kind: KitButtonStyle.Kind, compact: Bool = false, fullWidth: Bool = false) -> KitButtonStyle {
        KitButtonStyle(kind: kind, compact: compact, fullWidth: fullWidth)
    }
}

// MARK: - Pills

/// The web's `HeroChip` and header facts: an ink pill with cream text, an
/// outline pill, or a pill on a tint. An optional leading count disc (the
/// Masthead's "6 to review in Sort") or SF symbol.
struct KitPill: View {
    enum Tone { case ink, outline, wash, alert, field }
    let text: String
    var tone: Tone = .outline
    var count: Int?
    var symbol: String?
    /// A category's icon tile, drawn at the start instead of `symbol`.

    var body: some View {
        HStack(spacing: 8) {
            if let count {
                Text("\(count)")
                    .font(.figure(13, relativeTo: .footnote))
                    .foregroundStyle(tone == .ink ? NirColor.ink : NirColor.background)
                    .frame(minWidth: 24, minHeight: 24)
                    .padding(.horizontal, count > 9 ? 4 : 0)
                    .background(tone == .ink ? NirColor.background : NirColor.ink, in: Capsule())
            }
            if let symbol {
                Image(systemName: symbol).font(.system(size: 12, weight: .bold))
            }
            Text(text)
                .font(.ui(13.5, .uiStrong, relativeTo: .footnote))
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.leading, count == nil ? 12 : 5)
        .padding(.trailing, 12)
        .frame(minHeight: 32)
        .background(background, in: Capsule())
        .overlay {
            if tone == .outline { Capsule().strokeBorder(NirColor.ink, lineWidth: 1.5) }
            if tone == .alert { Capsule().strokeBorder(NirColor.alert, lineWidth: 1) }
        }
        .fixedSize()
    }

    private var foreground: Color {
        switch tone {
        case .ink: NirColor.background
        case .outline, .wash, .field: NirColor.ink
        case .alert: NirColor.alert
        }
    }

    private var background: Color {
        switch tone {
        case .ink: NirColor.ink
        case .outline: NirColor.surface
        case .wash: NirColor.wash
        case .alert: .clear
        case .field: Color.white.opacity(0.55)
        }
    }
}

/// A status in glyph plus words, never colour alone (Settings' `StatusChip`).
struct KitStatusChip: View {
    enum Status { case on, off, warn, alert }
    let status: Status
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: glyph).font(.system(size: 10, weight: .heavy))
            Text(text).font(.ui(13, .uiStrong, relativeTo: .footnote)).lineLimit(1)
        }
        .foregroundStyle(status == .alert ? NirColor.alert : NirColor.onField)
        .padding(.horizontal, 10)
        .frame(minHeight: 26)
        .background(background, in: Capsule())
        .overlay {
            if status == .off { Capsule().strokeBorder(NirColor.line, lineWidth: 1) }
            if status == .alert { Capsule().strokeBorder(NirColor.alert, lineWidth: 1) }
        }
        .environment(\.colorScheme, status == .off || status == .alert ? colorScheme : .light)
        .fixedSize()
    }

    @Environment(\.colorScheme) private var colorScheme

    private var glyph: String {
        switch status {
        case .on: "checkmark"
        case .off: "circle"
        case .warn: "exclamationmark"
        case .alert: "xmark"
        }
    }

    private var background: Color {
        switch status {
        case .on: NirColor.green
        case .warn: NirColor.amber
        case .off, .alert: .clear
        }
    }
}


// MARK: - Capsule tabs

/// A scrolling row of capsules: the selected one is ink with cream letters,
/// the rest are hairline outlines. The phone's segment control for four or
/// more options.
struct KitCapsules<Value: Hashable>: View {
    struct Item {
        let value: Value
        let title: String
        var count: Int?
    }

    let items: [Item]
    @Binding var selection: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.value) { item in
                    let on = item.value == selection
                    Button {
                        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: reduceMotion ? 0.01 : 0.2)) {
                            selection = item.value
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(item.title)
                                .font(.ui(14, .uiStrong, relativeTo: .subheadline))
                                .foregroundStyle(on ? NirColor.background : NirColor.ink)
                            if let count = item.count {
                                Text("\(count)")
                                    .font(.figure(12, relativeTo: .caption))
                                    .foregroundStyle(on ? NirColor.ink : NirColor.dim2)
                                    .padding(.horizontal, 6)
                                    .frame(minHeight: 18)
                                    .background(on ? NirColor.background : NirColor.wash, in: Capsule())
                            }
                        }
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(on ? NirColor.ink : Color.clear, in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? NirColor.ink : NirColor.rule, lineWidth: 1))
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .contentMargins(.horizontal, 0, for: .scrollContent)
    }
}
