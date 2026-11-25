import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Nir · colour
///
/// Mirrors `web/app/tokens.css` one for one. Every light value below is the
/// web's hex exactly; the contrast ratios in the comments are the measured ones
/// from that file and are only true on cream, so do not reuse them to justify a
/// colour on any other ground.
///
/// Warm cream is load-bearing. A cold blue-on-white SaaS base is an explicit
/// anti-pattern for this product.
///
/// DARK MODE follows the website's dark palette: warm near-black rather than
/// pure black. The four fills keep their hue in dark and only soften, so
/// they stay identity rather than chrome.
public enum NirColor {

    // surface

    /// `--bg` #FAF5F2. The canvas. Every screen starts here.
    public static let background = Color(light: 0xFAF5F2, dark: 0x100E0D)
    /// `--ink` #1A1A1A. Text, borders, the one fill. 16.08:1 on `--bg`.
    public static let ink = Color(light: 0x1A1A1A, dark: 0xECE5DE)
    /// `--rule` #E2D8D0. 1px row dividers only. 1.30:1, decorative: never a
    /// component boundary (that is `ink` at `NirStroke.panel`) and never a
    /// carrier of state.
    public static let rule = Color(light: 0xE2D8D0, dark: 0x3B342E)
    /// `--ink-wash` #F1E8E2. Row hover/pressed fill. A whisper, not a surface.
    public static let wash = Color(light: 0xF1E8E2, dark: 0x2D2722)
    /// `--hero-field` #FCE4CA. The sign-in hero panel only.
    public static let heroField = Color(light: 0xFCE4CA, dark: 0x3A2C1C)
    /// The panel ground. A touch lighter than the canvas in light mode and a
    /// touch lifted in dark, so a panel reads as a surface held by a `rule`
    /// hairline rather than by a heavy ink stroke. Matches the website.
    public static let surface = Color(light: 0xFFFDFB, dark: 0x1F1B18)
    /// The field and control border. Stronger than `rule`, quieter than `ink`.
    public static let line = Color(light: 0xD9CEC5, dark: 0x6C6158)

    // secondary text · READ THIS BEFORE YOU PICK ONE
    //
    // These two are NOT interchangeable. The split is the single most misusable
    // thing in the system.
    //
    //   dim    4.37:1  FAILS AA at body size.
    //          Permitted ONLY on mono micro-labels: uppercase, at
    //          NirType.micro / .label / .meta, with the tracking those rungs
    //          carry. Those are glanced, not read, and the tracking buys back
    //          the legibility the ratio loses. Never on a sentence.
    //
    //   dim2   5.71:1  PASSES AA at every size.
    //          REQUIRED for any secondary text a person actually reads: helper
    //          copy, sub-headings, notice detail, empty-state sentences, row
    //          sub-lines, nav labels, table meta prose.
    //
    // If you are about to set `dim` on something with a verb in it, you want
    // `dim2`.

    /// `--dim` #7D7169. Mono micro-labels ONLY. See the rule above.
    public static let dim = Color(light: 0x7D7169, dark: 0x9D9187)
    /// `--dim-2` #6B5F57. Every piece of secondary text that is read.
    public static let dim2 = Color(light: 0x6B5F57, dark: 0xBBAFA4)

    // the four fills
    //
    // Pink, green and blue are identity colours for large fields (the Today
    // hero, tiles, bands). Amber is reserved: it only ever means clinical
    // attention, never decoration. Green on a field means "done" or
    // "confirmed", and Unknown is never filled green.

    /// `--bucket-fixed` amber. Clinical attention only.
    public static let amber = Color(light: 0xF1A007, dark: 0xD99A2B)
    /// `--bucket-invest` green. Taken, done, confirmed.
    public static let green = Color(light: 0x23B471, dark: 0x3AA874)
    /// `--bucket-savings` blue. Records, results, reading.
    public static let blue = Color(light: 0x5483D3, dark: 0x7096DC)
    /// `--bucket-guiltfree` pink. The hero field.
    public static let pink = Color(light: 0xF9ACCE, dark: 0xE6A3C1)

    // system colours · never a category
    //
    // Reserved. A chip may never be assigned either one, and neither may ever be
    // used decoratively.

    /// `--focus` #14199C. 11.77:1 on cream, and 1.37:1 on ink: a focus ring
    /// drawn inside or directly against an ink fill is effectively invisible, so
    /// it is always drawn OUTSIDE the control, on the canvas. See
    /// `NirStroke.focus` and `NirSpace.focusOffset`.
    public static let focus = Color(light: 0x14199C, dark: 0x9EA3FF)
    /// `--alert` #A61B2B. 6.90:1 on cream. Clinical risk only (a safety
    /// notice, a result outside its range). Never decoration, never a plain
    /// error.
    public static let alert = Color(light: 0xA61B2B, dark: 0xF58A94)

    // on-bucket, stage and scrim

    /// `--on-bucket` #1A1A1A. Text and glyphs ON a bucket fill. The fills stay
    /// bright in both themes, so this stays near black in both.
    public static let onField = Color(hex: 0x1A1A1A)
    /// `--rail` the ink stage ground (the dark block inside a light page). In
    /// dark it sits BELOW the page, so it carries a `rule` hairline there.
    public static let stage = Color(light: 0x1A1A1A, dark: 0x0B0A09)
    /// `--rail-ink` text on the stage.
    public static let stageInk = Color(light: 0xFAF5F2, dark: 0xECE5DE)
    /// `--rail-dim` secondary text on the stage.
    public static let stageDim = Color(light: 0xA99C93, dark: 0xA89C92)
    /// `--rail-wash` hairlines and raised fills on the stage.
    public static let stageWash = Color(light: 0x2B2623, dark: 0x221E1B)
    /// The dim layer behind a sheet.
    public static let scrim = Color(light: 0x1A1A1A, dark: 0x000000)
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
