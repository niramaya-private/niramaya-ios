import SwiftUI

// Buttons, pills, chips and tabs in the website's language: everything
// interactive is a 10pt rounded rectangle, 44pt tall on a phone, system semibold (v3).

// MARK: - Buttons

/// The web's three button kinds.
///   primary    ink fill, cream text (`Button` primary)
///   secondary  surface fill, `line` outline, ink text (`Button` ghost)
///   quiet      a small wash capsule with ink text: the iOS bordered button.
///              Replaces the web's underlined link, which reads as a website
///              on a phone.
///   onField    ink fill on a colour field (a tile, a hero card)
struct KitButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet, destructive, mint }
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
                .background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .frame(minHeight: 44)
        default:
            configuration.label
                .font(.ui(compact ? 14 : 15, .uiStrong, relativeTo: .body))
                .lineLimit(2).multilineTextAlignment(.center)
                .foregroundStyle(foreground)
                .padding(.horizontal, compact ? 14 : 20)
                .frame(minHeight: compact ? 36 : 48)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(background, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .overlay {
                    if kind == .secondary { RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(NirColor.line, lineWidth: 1) }
                    if kind == .destructive { RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(NirColor.alert, lineWidth: 1) }
                }
                .contentShape(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .frame(minHeight: 44)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: NirColor.onAccent
        case .mint: NirColor.onAccent
        case .secondary, .quiet: NirColor.ink
        case .destructive: NirColor.alert
        }
    }

    private var background: Color {
        switch kind {
        case .primary: NirColor.ink
        case .mint: NirColor.accent
        case .secondary: NirColor.surface
        case .quiet, .destructive: .clear
        }
    }
}

extension ButtonStyle where Self == KitButtonStyle {
    static var kitPrimary: KitButtonStyle { KitButtonStyle(kind: .primary) }
    static var kitQuiet: KitButtonStyle { KitButtonStyle(kind: .quiet) }
    static func kit(_ kind: KitButtonStyle.Kind, compact: Bool = false, fullWidth: Bool = false) -> KitButtonStyle {
        KitButtonStyle(kind: kind, compact: compact, fullWidth: fullWidth)
    }
}

// MARK: - Pills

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
        ScrollViewReader { proxy in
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
                                .foregroundStyle(on ? NirColor.onAccent : NirColor.ink)
                            if let count = item.count {
                                Text("\(count)")
                                    .font(.figure(12, relativeTo: .caption))
                                    .foregroundStyle(on ? NirColor.ink : NirColor.dim2)
                                    .padding(.horizontal, 6)
                                    .frame(minHeight: 18)
                                    .background(on ? NirColor.background : NirColor.wash, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .background(on ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(on ? NirColor.ink : NirColor.rule, lineWidth: 1))
                        .frame(minHeight: 44)
                        .contentShape(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .id(item.value)
                }
            }
        }
        .contentMargins(.horizontal, 0, for: .scrollContent)
        // A selection made elsewhere (a deep link to Results) must not sit off screen.
        .onAppear { proxy.scrollTo(selection, anchor: .center) }
        .onChange(of: selection) { _, v in withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { proxy.scrollTo(v, anchor: .center) } }
        }
    }
}
