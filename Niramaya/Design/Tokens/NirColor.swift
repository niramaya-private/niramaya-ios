import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Nir · colour. THE ONE PLACE the app names a hex.
///
/// These are the product tokens of the web app and the landing page (`niramaya-web/src/app/tokens.css`):
/// paper, deep pine, mint, with saffron and rose as accents. Flat 2D, no shadows. Every screen reads these
/// names; a screen never carries a hex of its own.
///
/// The patient app is LIGHT ONLY (`UIUserInterfaceStyle` is Light in project.yml). The web is light with a
/// dark pine rail, and a dark mode of the phone app would need its own paper, so it is not offered. Because
/// of that every token has one value.
///
/// Secondary text: `dim` (4.37:1) is for uppercase micro labels only, `dim2` (5.71:1) for anything read.
public enum NirColor {

    // surface

    /// Neutral paper #F5F6F5 (v3: no cream). The paper. Every screen starts here.
    public static let background = Color(hex: 0xF5F6F5)
    /// `--ink` #0A2A25. Deep pine: text, the filled button, selected tabs.
    public static let ink = Color(hex: 0x0E1A17)
    /// `--rule` #DDE7E0. Row dividers and panel hairlines.
    public static let rule = Color(hex: 0xE2E5E3)
    /// `--ink-wash` #E6F2EC. Pressed rows, inner wells.
    public static let wash = Color(hex: 0xECEFED)
    /// `--surface` #FFFFFF. The card ground.
    public static let surface = Color(hex: 0xFFFFFF)
    /// `--line` #C9D9CF. The field and control border.
    public static let line = Color(hex: 0xC9CFCC)

    /// `--dim` #5A716A. Uppercase micro labels ONLY.
    public static let dim = Color(hex: 0x66706C)
    /// `--dim-2` #4B625C. Every piece of secondary text that is read.
    public static let dim2 = Color(hex: 0x4F5A56)

    // the brand

    /// `--pine` #0C4A41. The primary button on press, accents.
    public static let pine = Color(hex: 0x0A453B)
    /// `--pine-2` #0F6154. Switches, links, focus.
    public static let pine2 = Color(hex: 0x0D6354)
    /// `--mint` #62EBB3. The accent that says alive: taken, done, confirmed, the mascot.
    public static let mint = Color(hex: 0xD3EBE2)
    /// `--mint-soft` #B9F5DB.
    public static let mintSoft = Color(hex: 0xE5F1EC)
    /// `--hero-field` #D4E9DF. The calm hero card.
    public static let hero = Color(hex: 0xECEFED)
    /// Saffron, the mascot ring and the one warm accent. Not a clinical colour.
    public static let saffron = Color(hex: 0xE0A030)
    /// Rose tint (#F7D5CF), the second accent field and the avatar ground.
    public static let rose = Color(hex: 0xF7D5CF)
    /// Saffron tint (#F6E3BC).
    public static let saffronSoft = Color(hex: 0xF6E3BC)

    // v3 semantic names (spec 0039). Prefer these in new code.

    /// THE one accent: actions, selection, progress, Confirmed. Never a clinical colour.
    public static let accent = Color(hex: 0x0D6354)
    /// Text and glyphs on `accent` or on `ink`.
    public static let onAccent = Color(hex: 0xFFFFFF)
    /// Hairline: every divider and every card edge.
    public static let hairline = Color(hex: 0xE2E5E3)
    /// Quiet fill: pressed rows, inner wells, track of a progress bar.
    public static let fillQuiet = Color(hex: 0xECEFED)

    // clinical severity. The only place amber and red appear. Never decoration.

    /// Amber. Clinical attention only.
    public static let amber = Color(hex: 0xF1A007)
    /// `--alert` #C93232. Clinical stop only.
    public static let alert = Color(hex: 0xC93232)

    // older names, kept so call sites compile: they now name the brand fills

    /// Done, taken, confirmed: mint.
    public static let green = mint
    /// Information and reading: the calm hero field.
    public static let blue = hero
    /// The warm accent field: rose.
    public static let pink = rose

    // system

    /// `--focus` #0F6154.
    public static let focus = Color(hex: 0x0D6354)

    // on-field, stage and scrim

    /// Text and glyphs ON a field fill: pine.
    public static let onField = Color(hex: 0x0E1A17)
    /// `--rail` #04211D, the deep pine stage.
    public static let stage = Color(hex: 0x04211D)
    /// `--rail-ink` #E9F6F0, text on the stage.
    public static let stageInk = Color(hex: 0xE9F6F0)
    /// `--rail-dim` #9CC3B6, secondary text on the stage.
    public static let stageDim = Color(hex: 0x9CC3B6)
    /// `--rail-wash` #0B3A33, raised fills and hairlines on the stage.
    public static let stageWash = Color(hex: 0x0B3A33)
    /// The dim layer behind a sheet.
    public static let scrim = Color(hex: 0x04211D)
}

public extension Color {
    /// `color-mix(in srgb, top amount, base)`, resolved per appearance so the
    /// light and dark values each mix their own pair.
    static func mix(_ top: Color, into base: Color, _ amount: Double) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { traits in
            let a = UIColor(top).resolvedColor(with: traits)
            let b = UIColor(base).resolvedColor(with: traits)
            var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            let t = CGFloat(amount)
            return UIColor(red: r2 + (r1 - r2) * t, green: g2 + (g1 - g2) * t, blue: b2 + (b1 - b2) * t, alpha: 1)
        })
        #else
        return top.opacity(amount)
        #endif
    }

    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    init(light: UInt32, dark: UInt32) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(Color(hex: isDark ? dark : light))
        })
        #else
        self.init(hex: light)
        #endif
    }
}
