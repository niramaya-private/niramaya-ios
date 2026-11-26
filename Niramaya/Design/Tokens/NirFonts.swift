import SwiftUI
import UIKit

/// Niramaya · the typefaces
///
/// Fraunces SemiBold for display (the serif titles of the web app), Geist 400/500/600 for UI and Geist Mono 500
/// for figures. Noto Serif and Noto Sans Devanagari are bundled for Hindi and Marathi: Geist and Fraunces carry
/// no Devanagari, so in those two languages each face is given a cascade (Latin from the brand face, Devanagari
/// from Noto) and a medicine name or a dose stays in the brand face next to the Hindi text.
/// The real files are bundled (Resources/Fonts) and registered through `UIAppFonts` in project.yml.
///
/// All of them are SIL Open Font Licence 1.1. The licence texts ship next to the binaries (`OFL-*.txt`).
public enum NirFontFace: String, CaseIterable, Sendable {
    /// Fraunces SemiBold, the serif display face. Not below 20pt.
    case display = "Fraunces-SemiBold"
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

    /// The Devanagari face that stands in for this one in Hindi and Marathi.
    var devanagariName: String {
        switch self {
        case .display: "NotoSerifDevanagari-Bold"
        case .uiStrong: "NotoSansDevanagari-Bold"
        case .ui, .uiMedium, .mono: "NotoSansDevanagari-Regular"
        }
    }

    /// (ascent + descent + lineGap) / unitsPerEm, read off each file's `hhea`.
    ///
    /// SwiftUI's `lineSpacing` is EXTRA space between lines, not a line height,
    /// so turning a `--leading-*` multiple into it needs the face's own
    /// intrinsic multiple subtracted first.
    public var intrinsicLineHeight: CGFloat {
        switch self {
        case .display: 1.23
        case .ui, .uiMedium, .uiStrong, .mono: 1.30
        }
    }
}

/// Hindi and Marathi get the cascade fonts. Read when a font is made, which is whenever a view body runs.
enum NirScript {
    static var devanagari: Bool { ["hi", "mr"].contains(L.code) }
}

private func cascaded(_ face: NirFontFace, size: CGFloat) -> UIFont {
    let base = UIFont(name: face.postScriptName, size: size) ?? .systemFont(ofSize: size)
    let fallback = UIFontDescriptor(name: face.devanagariName, size: size)
    let d = base.fontDescriptor.addingAttributes([.cascadeList: [fallback]])
    return UIFont(descriptor: d, size: size)
}

public extension Font {
    /// A face at a fixed point size, with Dynamic Type scaling relative to
    /// `textStyle`. Prefer a `NirType` rung over calling this directly.
    static func nir(_ face: NirFontFace, size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        if NirScript.devanagari {
            return Font(UIFontMetrics(forTextStyle: textStyle.uiStyle).scaledFont(for: cascaded(face, size: size)))
        }
        return .custom(face.postScriptName, size: size, relativeTo: textStyle)
    }

    /// A face at a size that does not respond to Dynamic Type.
    static func nirFixed(_ face: NirFontFace, size: CGFloat) -> Font {
        NirScript.devanagari ? Font(cascaded(face, size: size)) : .custom(face.postScriptName, fixedSize: size)
    }
}
