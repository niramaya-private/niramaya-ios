import SwiftUI
import UIKit

/// Niramaya · the typefaces (v3, spec 0039)
///
/// ONE family: the system face (SF Pro, with the system's own Devanagari, Tamil, Telugu, Kannada, Malayalam
/// and Bengali cascades, so all eight languages look native and need no cascade table). Hierarchy comes from
/// size and weight only. Figures use tabular digits so a column of doses or lab values aligns.
///
/// The one exception is the wordmark: Fraunces SemiBold is bundled and used by `NirBrandMark` only. Nothing
/// else in the app sets Fraunces. The Geist and Noto files are no longer referenced by the UI.
///
/// The case names are kept from v2 so every call site compiles; each now names a weight of the system face.
public enum NirFontFace: String, CaseIterable, Sendable {
    /// Titles. System bold at 28 and up, semibold below.
    case display = "Fraunces-SemiBold"
    /// Regular.
    case ui = "Geist-Regular"
    /// Medium.
    case uiMedium = "Geist-Medium"
    /// Semibold.
    case uiStrong = "Geist-SemiBold"
    /// Medium with tabular digits: every figure.
    case mono = "GeistMono-Medium"
    /// The wordmark only (Fraunces SemiBold).
    case brand = "Fraunces-Brand"

    public var postScriptName: String { rawValue }

    /// SF line height is about 1.19 of the size.
    public var intrinsicLineHeight: CGFloat { 1.19 }

    func weight(at size: CGFloat) -> UIFont.Weight {
        switch self {
        case .display: size >= 28 ? .bold : .semibold
        case .ui: .regular
        case .uiMedium, .mono: .medium
        case .uiStrong: .semibold
        case .brand: .semibold
        }
    }
}

/// Kept for call sites that asked whether the cascade fonts were in use. The system face needs none.
enum NirScript { static var devanagari: Bool { false } }

private func base(_ face: NirFontFace, size: CGFloat) -> UIFont {
    if face == .brand { return UIFont(name: "Fraunces-SemiBold", size: size) ?? .systemFont(ofSize: size, weight: .semibold) }
    return .systemFont(ofSize: size, weight: face.weight(at: size))
}

public extension Font {
    /// A face at a size that scales with Dynamic Type relative to `textStyle`. Prefer a `NirType` rung.
    static func nir(_ face: NirFontFace, size: CGFloat, relativeTo textStyle: Font.TextStyle) -> Font {
        let f = Font(UIFontMetrics(forTextStyle: textStyle.uiStyle).scaledFont(for: base(face, size: size)))
        return face == .mono ? f.monospacedDigit() : f
    }

    /// A face at a size that does not respond to Dynamic Type.
    static func nirFixed(_ face: NirFontFace, size: CGFloat) -> Font {
        let f = Font(base(face, size: size))
        return face == .mono ? f.monospacedDigit() : f
    }
}
