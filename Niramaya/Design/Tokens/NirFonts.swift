import SwiftUI

/// Niramaya · the three typefaces
///
/// Bricolage Grotesque 800 for display, Geist 400/500/600 for UI and Geist Mono
/// 500 for every figure. The real files are bundled (Resources/Fonts) and
/// registered through `UIAppFonts` in project.yml, rather than approximated
/// with the system faces. One static file per weight, with a deterministic
/// PostScript name, so a weight can never drift.
///
/// All three are SIL Open Font Licence 1.1. The licence text ships next to the
/// binaries (`OFL-*.txt` in Resources/Fonts) because the licence requires it
/// to travel with the fonts.
public enum NirFontFace: String, CaseIterable, Sendable {
    /// Bricolage Grotesque ExtraBold. NEVER below 22pt.
    case display = "BricolageGrotesque-ExtraBold"
    /// Geist Regular.
    case ui = "Geist-Regular"
    /// Geist Medium, for UI that sits beside figures.
    case uiMedium = "Geist-Medium"
    /// Geist SemiBold.
    case uiStrong = "Geist-SemiBold"
    /// Geist Mono Medium. Every figure and every micro label.
    case mono = "GeistMono-Medium"

    /// What `Font.custom` is given.
    public var postScriptName: String { rawValue }

    /// (ascent + descent + lineGap) / unitsPerEm, read off each file's `hhea`.
    ///
    /// SwiftUI's `lineSpacing` is EXTRA space between lines, not a line height,
    /// so turning a `--leading-*` multiple into it needs the face's own
    /// intrinsic multiple subtracted first.
    public var intrinsicLineHeight: CGFloat {
        switch self {
        case .display: 1.20
        case .ui, .uiMedium, .uiStrong, .mono: 1.30
        }
    }
}

public extension Font {
    /// A face at a fixed point size, with Dynamic Type scaling relative to
    /// `textStyle`. Prefer a `NirType` rung over calling this directly.
    static func nir(_ face: NirFontFace, size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        .custom(face.postScriptName, size: size, relativeTo: textStyle)
    }

    /// A face at a size that does not respond to Dynamic Type. Only for the
    /// giant figures, which fit their panel by shrinking rather than growing.
    static func nirFixed(_ face: NirFontFace, size: CGFloat) -> Font {
        .custom(face.postScriptName, fixedSize: size)
    }
}
