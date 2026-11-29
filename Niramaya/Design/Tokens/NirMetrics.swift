import SwiftUI

/// Nir · spacing. 2pt base, 14 rungs.
///
/// Two rungs are structural and should be treated as fixed:
///   `row`   the row grid gap
///   `panel` the panel inner padding
public enum NirSpace {
    public static let x2: CGFloat = 2
    public static let x8: CGFloat = 8
    public static let x12: CGFloat = 12
    public static let x14: CGFloat = 14
    public static let x18: CGFloat = 18
    public static let x22: CGFloat = 22
    public static let x26: CGFloat = 26
    public static let x32: CGFloat = 32

    /// The row grid gap. Structural.
    public static let row = x14
    /// The panel inner padding. Structural: every container (panel, colour
    /// field, ink stage, hero card) pads its content by this, on a phone.
    public static let panel = x18
    /// The gap between panels on a page.
    public static let stack = x22

    /// The focus ring's distance from the control it belongs to. The ring is
    /// always drawn OUTWARD onto the canvas, because `NirColor.focus` on ink
    /// measures 1.37:1 and an inset ring on a filled control is invisible.
    public static let focusOffset: CGFloat = 3

    /// The platform minimum touch target. Anything smaller than this that a
    /// thumb has to hit gets padded out to it with `.nirTapTarget()`.
    public static let tapTarget: CGFloat = 44

    /// The chip's diameter in a row, and the diameter of the dense variant used
    /// in legends. Fixed so the chip column never wavers as the eye scans down.
    public static let chip: CGFloat = 30
}

/// Nir · stroke.
///
/// Phase 60: depth is a hairline plus ONE soft layered shadow on containers (`nirLayered`), and a lit top
/// edge in dark. Nothing else casts a shadow. Every edge is still a stroke, so these weights carry hierarchy.
///
public enum NirStroke {
    /// Row dividers, in `NirColor.rule`. Decorative only.
    public static let hair: CGFloat = 1
    /// THE structural weight: panels, fields, pills, chips. If it is a boundary,
    /// it is this.
    public static let panel: CGFloat = 1
    /// The dotted connector. Deliberately 0.1 above the panel weight so it reads
    /// as drawn rather than as built.
    public static let tether: CGFloat = 1.6
    /// Icon glyphs on a 24 unit grid.
    public static let icon: CGFloat = 2
    /// The focus ring. Never thinner.
    public static let focus: CGFloat = 2.5
    /// Hero chips.
    public static let display: CGFloat = 2

}

/// Nir · radius. One radius per level of nesting, and only two levels.
///
///   level 0  `panel` 22: every container that sits on the page. Panels,
///            colour fields, ink stages, hero cards, grid tiles, notices.
///   level 1  `tile` 14: anything drawn inside a container (a cream window on
///            a field, a treemap cell, a day square, an inner tile).
///   controls `pill`: buttons, chips, fields, bars (always `Capsule()`).
///
/// `card` and `notice` are kept as names so older call sites compile; they are
/// the container radius now. Two containers of the same role side by side
/// never differ in corner, which is what made some cards read as "bigger".
public enum NirRadius {
    /// The focus-ring corner on inline text.
    public static let xs: CGFloat = 4
    /// Level 1: blocks inside a container.
    public static let sm: CGFloat = 8
    /// Level 1: inner tiles (treemap cells, day squares, field windows).
    public static let tile: CGFloat = 12
    /// The six OTP boxes.
    public static let otp: CGFloat = 10
    /// Notices: a container, so level 0.
    public static let notice: CGFloat = 16
    /// THE container radius: panels, fields, stages, cards, sheets' cards.
    public static let panel: CGFloat = 20
    /// Same as `panel`. Kept for call sites from the 26pt era.
    public static let card: CGFloat = 20
    /// v3: buttons, fields, segmented controls and tabs. A rounded rectangle, not a capsule.
    public static let control: CGFloat = 14
    /// Buttons, fields, chips, bars. A true pill, so this is only ever
    /// used through `Capsule()`.
    public static let pill: CGFloat = 999
}

public extension View {
    /// Grows a small control's hit area to the 44pt platform minimum without
    /// drawing it any bigger. Row icon buttons, reorder arrows and inline links
    /// are 14 to 22pt, which a mouse lands easily and a thumb does not.
    func nirTapTarget() -> some View {
        contentShape(Rectangle())
            .frame(minWidth: NirSpace.tapTarget, minHeight: NirSpace.tapTarget)
    }
}
