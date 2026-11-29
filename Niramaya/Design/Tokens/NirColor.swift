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
/// Phase 60: the app follows the system appearance. Every token below carries a light and a dark value and
/// resolves itself against the trait environment, so no screen branches on the scheme. Dark is a near-black
/// pine ground (#080C0B) with layered surfaces (#111816, #1A2420) and mint as the accent. The stage tokens
/// (`stage`, `stageInk`, `stageDim`, `stageWash`) are the same in both: the hero card is always deep pine.
///
/// Secondary text: `dim` (4.37:1) is for uppercase micro labels only, `dim2` (5.71:1) for anything read.
public enum NirColor {

    // surface

    /// Neutral paper #F5F6F5 (v3: no cream). The paper. Every screen starts here.
    public static let background = Color(light: 0xF5F6F5, dark: 0x080C0B)
    /// `--ink` #0A2A25. Deep pine: text, the filled button, selected tabs.
    public static let ink = Color(light: 0x0E1A17, dark: 0xEAF2EE)
    /// `--rule` #DDE7E0. Row dividers and panel hairlines.
    public static let rule = Color(light: 0xE2E5E3, dark: 0x1F2926)
    /// `--ink-wash` #E6F2EC. Pressed rows, inner wells.
    public static let wash = Color(light: 0xECEFED, dark: 0x1A2420)
    /// `--surface` #FFFFFF. The card ground.
    public static let surface = Color(light: 0xFFFFFF, dark: 0x111816)
    /// `--line` #C9D9CF. The field and control border.
    public static let line = Color(light: 0x858E8A, dark: 0x5A6963)   // QA: 3.4:1 on white, 3.1:1 on paper (was 1.6:1): a control border must be visible (WCAG 1.4.11)

    /// `--dim` #5A716A. Uppercase micro labels ONLY.
    public static let dim = Color(light: 0x66706C, dark: 0x93A09A)
    /// `--dim-2` #4B625C. Every piece of secondary text that is read.
    public static let dim2 = Color(light: 0x4F5A56, dark: 0xADB9B3)

    // the brand

    /// `--pine` #0C4A41. The primary button on press, accents.
    public static let pine = Color(light: 0x0A453B, dark: 0x0F6154)
    /// `--pine-2` #0F6154. Switches, links, focus.
    public static let pine2 = Color(light: 0x0D6354, dark: 0x58D3AE)
    /// `--mint` #62EBB3. The accent that says alive: taken, done, confirmed, the mascot.
    public static let mint = Color(light: 0xD3EBE2, dark: 0x143D34)
    /// `--mint-soft` #B9F5DB.
    public static let mintSoft = Color(light: 0xE5F1EC, dark: 0x102B25)
    /// `--hero-field` #D4E9DF. The calm hero card.
    public static let hero = Color(light: 0xECEFED, dark: 0x1A2420)
    /// Saffron, the mascot ring and the one warm accent. Not a clinical colour.
    public static let saffron = Color(hex: 0xE0A030)
    /// Rose tint (#F7D5CF), the second accent field and the avatar ground.
    public static let rose = Color(light: 0xF7D5CF, dark: 0x3B1F1B)
    /// Saffron tint (#F6E3BC).
    public static let saffronSoft = Color(light: 0xF6E3BC, dark: 0x3A2F14)

    // v3 semantic names (spec 0039). Prefer these in new code.

    /// THE one accent: actions, selection, progress, Confirmed. Never a clinical colour.
    public static let accent = Color(light: 0x0D6354, dark: 0x58D3AE)
    /// Text on `pine` (a badge, a number disc): white in light, pale pine ink in dark (the dark pine is too deep for `onAccent`).
    public static let onPine = Color(light: 0xFFFFFF, dark: 0xEAF2EE)
    /// Text and glyphs on `accent` or on `ink`.
    public static let onAccent = Color(light: 0xFFFFFF, dark: 0x04211D)
    /// Hairline: every divider and every card edge.
    public static let hairline = Color(light: 0xE2E5E3, dark: 0x1F2926)
    /// Quiet fill: pressed rows, inner wells, track of a progress bar.
    public static let fillQuiet = Color(light: 0xECEFED, dark: 0x1A2420)

    // clinical severity. The only place amber and red appear. Never decoration.

    /// Amber. Clinical attention only.
    public static let amber = Color(hex: 0xF1A007)
    /// `--alert` #C93232. Clinical stop only.
    public static let alert = Color(light: 0xC93232, dark: 0xF0706B)

    // older names, kept so call sites compile: they now name the brand fills

    /// Done, taken, confirmed: mint.
    public static let green = mint
    /// Information and reading: the calm hero field.
    public static let blue = hero
    /// The warm accent field: rose.
    public static let pink = rose

    // system

    /// `--focus` #0F6154.
    public static let focus = Color(light: 0x0D6354, dark: 0x58D3AE)

    // on-field, stage and scrim

    /// Text and glyphs ON a field fill: pine.
    public static let onField = Color(light: 0x0E1A17, dark: 0xEAF2EE)
    /// `--rail` #04211D, the deep pine stage.
    public static let stage = Color(hex: 0x04211D)
    /// `--rail-ink` #E9F6F0, text on the stage.
    public static let stageInk = Color(hex: 0xE9F6F0)
    /// `--rail-dim` #9CC3B6, secondary text on the stage.
    public static let stageDim = Color(hex: 0xAAD0C3)   // QA: 4.8:1 on the lit corner of the hero card (was 4.2:1)
    /// `--rail-wash` #0B3A33, raised fills and hairlines on the stage.
    public static let stageWash = Color(hex: 0x0B3A33)
    /// Phase 60: the lit corner of the hero card's gradient, one step above the stage.
    public static let stageLift = Color(hex: 0x0E5A4D)
    /// Phase 60: the soft glow in the hero card's corner and the lit end of a ring. Decoration and progress only.
    public static let glow = Color(hex: 0x62EBB3)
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
