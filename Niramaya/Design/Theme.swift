import SwiftUI
import UIKit

// MARK: Colour tokens (mirror niramaya-docs/design/shared/tokens.css, light and dark)

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }

    static let paper = Color(light: 0xFBFAF7, dark: 0x0F1512)
    static let surface = Color(light: 0xFFFFFF, dark: 0x151D19)
    static let wash = Color(light: 0xF3F1EB, dark: 0x1B2520)
    static let line = Color(light: 0xE4E1D8, dark: 0x26322C)
    static let ink = Color(light: 0x16201B, dark: 0xE8EEE9)
    static let muted = Color(light: 0x5B6860, dark: 0x9AA8A0)
    static let neem50 = Color(light: 0xEAF4EF, dark: 0x13241D)
    static let neem100 = Color(light: 0xCFE6DB, dark: 0x1A3328)
    static let neem300 = Color(hex: 0x7FB89F)
    static let neem500 = Color(hex: 0x2E8A68)
    static let neem600 = Color(hex: 0x1F6F54)
    static let neem700 = Color(hex: 0x185A44)
    static let neem900 = Color(hex: 0x0E3527)
    /// Primary action colour. Dark mode uses the lighter green so buttons and links keep contrast.
    static let accent = Color(light: 0x1F6F54, dark: 0x2E8A68)
    /// Links and small text in the accent family.
    static let accentText = Color(light: 0x1F6F54, dark: 0x7FB89F)
    static let onAccent = Color.white
    static let saffron = Color(hex: 0xE0A030)
    static let saffron50 = Color(light: 0xFBF1DB, dark: 0x33290F)
    static let stop = Color(light: 0xB3261E, dark: 0xF2928B)
    static let stopBg = Color(light: 0xFBE9E7, dark: 0x3A1D1B)
    static let check = Color(light: 0xB26A00, dark: 0xE8B35A)
    static let checkBg = Color(light: 0xFFF1D9, dark: 0x352A14)
    static let info = Color(light: 0x2B5FA8, dark: 0x8DB4E8)
    static let infoBg = Color(light: 0xE6EEF9, dark: 0x17263A)
    static let fine = Color(light: 0x2E7D4F, dark: 0x7FCB9C)
    static let fineBg = Color(light: 0xE4F3EA, dark: 0x15301F)
    static let unknown = Color(light: 0x7A8580, dark: 0x8C9993)
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: Type. Fraunces for display, Inter for UI, JetBrains Mono for data. Bundled in Resources/Fonts.

extension Font {
    /// Fraunces display, scales with Dynamic Type. Pass the text style it should scale like.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .custom("Fraunces-SemiBold", size: size, relativeTo: style)
    }
    static func ui(_ size: CGFloat = 17, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        let name = weight == .semibold || weight == .bold ? "Inter-SemiBold" : (weight == .medium ? "Inter-Medium" : "Inter-Regular")
        return .custom(name, size: size, relativeTo: style)
    }
    static func data(_ size: CGFloat = 17, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight == .medium || weight == .semibold ? "JetBrainsMono-Medium" : "JetBrainsMono-Regular", size: size, relativeTo: style)
    }
    // Named roles used across screens.
    static let screenTitle = Font.display(34, relativeTo: .largeTitle)
    static let pageTitle = Font.display(30, relativeTo: .title)
    static let sectionTitle = Font.ui(15, .semibold, relativeTo: .subheadline)
    static let rowTitle = Font.ui(17, .semibold)
    static let bodyUI = Font.ui(17)
    static let caption13 = Font.ui(13, .medium, relativeTo: .footnote)
    static let eyebrow = Font.ui(13, .semibold, relativeTo: .footnote)
}

// MARK: Spacing, radii, motion

enum Space {
    static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 32, huge: CGFloat = 48
    static let margin: CGFloat = 20
    static let rowMin: CGFloat = 56
    static let target: CGFloat = 44
}

enum Radius {
    static let card: CGFloat = 12, input: CGFloat = 8, pill: CGFloat = 999
}

/// settle: default ease out. spring: for things that arrive. exit: fast ease in. Reduced motion callers pass `reduced: true` and get a plain fade.
enum Motion {
    static let settle = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.2)
    static let settleLong = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.32)
    static let quick = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.12)
    static let spring = Animation.spring(response: 0.45, dampingFraction: 0.72)
    static let exit = Animation.timingCurve(0.4, 0, 1, 1, duration: 0.12)

    static func pick(_ a: Animation, reduced: Bool) -> Animation { reduced ? quick : a }
}

// MARK: Haptics. One vocabulary, see design/ios/LAYOUT-NOTES.md.

enum Haptic {
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func rigid() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: Severity. Red and amber only ever mean clinical severity. Always icon plus word.

enum Severity: String {
    case stop, check, info, fine, notChecked
    var color: Color { switch self { case .stop: .stop; case .check: .check; case .info: .info; case .fine: .fine; case .notChecked: .unknown } }
    var bg: Color { switch self { case .stop: .stopBg; case .check: .checkBg; case .info: .infoBg; case .fine: .fineBg; case .notChecked: .wash } }
    var icon: String { switch self { case .stop: "exclamationmark.octagon.fill"; case .check: "exclamationmark.triangle.fill"; case .info: "info.circle.fill"; case .fine: "checkmark.circle.fill"; case .notChecked: "minus.circle" } }
    var labelKey: LocalizedStringKey { switch self { case .stop: "severity.stop"; case .check: "severity.check"; case .info: "severity.info"; case .fine: "severity.fine"; case .notChecked: "severity.not_checked" } }
}

/// Draft, Confirmed, Unknown. Unknown is never green and never shown as OK.
enum ChipState {
    case draft, confirmed, unknown
    init(_ raw: String?) { switch raw { case "confirmed": self = .confirmed; case "draft": self = .draft; default: self = .unknown } }
}

extension View {
    /// Applies a conditional modifier without changing identity of the rest of the chain.
    @ViewBuilder func `if`<T: View>(_ cond: Bool, _ f: (Self) -> T) -> some View { if cond { f(self) } else { self } }
}
