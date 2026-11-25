import SwiftUI

/// One rung of the type scale: a face, a size, the tracking that rung carries,
/// its leading, and the Dynamic Type style it scales against.
///
/// Tracking is stored in EM, the way the web states it, and turned into points
/// against the SCALED size at render time. Storing points would mean a label
/// that is correctly tracked at the default text size and visibly loose at an
/// accessibility one.
public struct NirTextStyle: Sendable, Hashable {
    public let face: NirFontFace
    /// The web's `--type-*` value, in points.
    public let size: CGFloat
    /// The web's `--tracking-*` value, in em. Zero for everything that is read
    /// as prose.
    public let trackingEm: CGFloat
    /// The web's `--leading-*` multiple.
    public let lineHeight: CGFloat
    /// The Dynamic Type rung this scales with.
    public let relativeTo: Font.TextStyle
    /// Whether the rung is set in caps. The three mono micro rungs are; nothing
    /// else is.
    public let isUppercase: Bool
    /// Whether the rung scales with Dynamic Type at all. False only for the two
    /// giant figures, which already sit far above any legibility floor and fit
    /// their panel by shrinking rather than by growing.
    public let scales: Bool

    public init(
        face: NirFontFace,
        size: CGFloat,
        trackingEm: CGFloat = 0,
        lineHeight: CGFloat,
        relativeTo: Font.TextStyle,
        isUppercase: Bool = false,
        scales: Bool = true
    ) {
        self.face = face
        self.size = size
        self.trackingEm = trackingEm
        self.lineHeight = lineHeight
        self.relativeTo = relativeTo
        self.isUppercase = isUppercase
        self.scales = scales
    }

    public var font: Font {
        scales
            ? .nir(face, size: size, relativeTo: relativeTo)
            : .nirFixed(face, size: size)
    }

    /// Extra space between lines for a given rendered size. SwiftUI's
    /// `lineSpacing` is a gap, not a line height, so the face's own intrinsic
    /// multiple comes off first. A rung tighter than its face's intrinsic
    /// leading (the display rungs at 1.05) clamps to zero: SwiftUI has no way to
    /// pull lines closer than the font's own metrics, and every one of those
    /// rungs is a single line in practice.
    public func lineSpacing(at renderedSize: CGFloat) -> CGFloat {
        max(0, renderedSize * (lineHeight - face.intrinsicLineHeight))
    }
}

/// Nir · the 12 rung type scale, from `web/app/tokens.css`.
///
/// Three faces, no overlap. `display` is never used below 22pt. `mono` is used
/// for EVERY rupee figure without exception, so amounts align in a column and
/// the eye can scan a ledger down its right edge.
///
/// The two load-bearing rungs are `figure1` (the Guilt-Free number, the
/// emotional centre of the product, one per screen and never two) and `body`.
public enum NirType {
    /// 12 · Geist medium · row sub-labels (was mono caps; see the page template)
    public static let micro = NirTextStyle(
        face: .uiMedium, size: 12, trackingEm: 0, lineHeight: 1.3,
        relativeTo: .caption
    )
    /// 12.5 · Geist medium · section labels
    public static let label = NirTextStyle(
        face: .uiMedium, size: 12.5, trackingEm: 0, lineHeight: 1.3,
        relativeTo: .footnote
    )
    /// 13 · mono · section numbers, timestamps
    public static let meta = NirTextStyle(
        face: .mono, size: 13, lineHeight: 1.25, relativeTo: .caption
    )
    /// 13.5 · ui · notice body, helper copy
    public static let caption = NirTextStyle(
        face: .ui, size: 13.5, lineHeight: 1.45, relativeTo: .footnote
    )
    /// 14.5 · ui · row names, nav labels
    public static let bodyS = NirTextStyle(
        face: .ui, size: 14.5, lineHeight: 1.45, relativeTo: .subheadline
    )
    /// 15 · ui · the default paragraph
    public static let body = NirTextStyle(
        face: .ui, size: 15, lineHeight: 1.55, relativeTo: .body
    )
    /// 16 · ui · form fields. Never below 16.
    public static let input = NirTextStyle(
        face: .ui, size: 16, lineHeight: 1.25, relativeTo: .body
    )
    /// 20 · Bricolage 800 · the title inside a panel (`text-h4`)
    public static let h4 = NirTextStyle(
        face: .display, size: 20, trackingEm: -0.03, lineHeight: 1.15, relativeTo: .headline
    )
    /// 22 · Bricolage 800 · section headings ("Where your income goes")
    public static let h3 = NirTextStyle(
        face: .display, size: 22, trackingEm: -0.035, lineHeight: 1.15, relativeTo: .title3
    )
    /// 26 · Bricolage 800 · module headings, sheet titles
    public static let h2 = NirTextStyle(
        face: .display, size: 26, trackingEm: -0.035, lineHeight: 1.05, relativeTo: .title2
    )
    /// 40 · display · page titles
    public static let h1 = NirTextStyle(
        face: .display, size: 40, trackingEm: -0.035, lineHeight: 1.05, relativeTo: .largeTitle
    )
    /// 11 · Geist Mono caps · the web's data caption ("A MONTH", "OF 31",
    /// "86% USED"): a unit or column caption NEXT TO a figure. Never a kicker
    /// above a heading, never a sentence.
    public static let dataCaption = NirTextStyle(
        face: .mono, size: 11, trackingEm: 0.13, lineHeight: 1.2,
        relativeTo: .caption2, isUppercase: true
    )
    /// 16 · Geist Mono · a rupee figure in a list row (`.money`).
    public static let money = NirTextStyle(
        face: .mono, size: 16, trackingEm: -0.02, lineHeight: 1.2, relativeTo: .body
    )
    /// 20 · Geist Mono · a figure in a tile or a stat strip (`.money text-h4`).
    public static let moneyL = NirTextStyle(
        face: .mono, size: 20, trackingEm: -0.02, lineHeight: 1.15, relativeTo: .title3
    )
    /// 26 · Geist Mono · the lead figure of a panel (`.money text-h3`).
    public static let moneyXL = NirTextStyle(
        face: .mono, size: 26, trackingEm: -0.02, lineHeight: 1.1, relativeTo: .title2
    )
    /// 112 · Bricolage 800 · THE poster figure (`DisplayFigure`). One per
    /// screen. Fixed size: `PosterFigure` fits it to its width.
    public static let poster = NirTextStyle(
        face: .display, size: 112, trackingEm: -0.04, lineHeight: 1.02,
        relativeTo: .largeTitle, scales: false
    )
    /// 52 · mono · Net Worth. The number you admire. Half the weight of
    /// attention of `figure1`, deliberately.
    public static let figure2 = NirTextStyle(
        face: .mono, size: 52, trackingEm: -0.02, lineHeight: 1.05,
        relativeTo: .largeTitle, scales: false
    )
    /// 108 · mono · Guilt-Free Money. The number that changes behaviour.
    /// ONE per screen, never two.
    public static let figure1 = NirTextStyle(
        face: .mono, size: 108, trackingEm: -0.02, lineHeight: 1.05,
        relativeTo: .largeTitle, scales: false
    )

    /// A strong variant of any UI rung, for the one word in a sentence that has
    /// to carry (`--weight-strong`, 600). Only meaningful on a `ui` rung.
    public static func strong(_ style: NirTextStyle) -> NirTextStyle {
        guard style.face == .ui else { return style }
        return NirTextStyle(
            face: .uiStrong, size: style.size, trackingEm: style.trackingEm,
            lineHeight: style.lineHeight, relativeTo: style.relativeTo,
            isUppercase: style.isUppercase, scales: style.scales
        )
    }
}

// Applying a rung

private struct NirTypeModifier: ViewModifier {
    let style: NirTextStyle
    /// The rung's size after Dynamic Type, used to scale the tracking and the
    /// leading with it. `@ScaledMetric` and `Font.custom(relativeTo:)` are
    /// driven by the same metrics, so the two stay in step.
    @ScaledMetric private var scaledSize: CGFloat

    init(style: NirTextStyle) {
        self.style = style
        _scaledSize = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        let size = style.scales ? scaledSize : style.size
        return content
            .font(style.font)
            .tracking(size * style.trackingEm)
            .lineSpacing(style.lineSpacing(at: size))
            .textCase(style.isUppercase ? .uppercase : nil)
    }
}

public extension View {
    /// Sets a rung of the Nir scale: the face, the size, its tracking, its
    /// leading and its casing, all together. Never set `.font` and `.tracking`
    /// separately: a tracked rung without its tracking is a different rung.
    func nirType(_ style: NirTextStyle) -> some View {
        modifier(NirTypeModifier(style: style))
    }
}
