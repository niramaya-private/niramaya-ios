import SwiftUI

// The phone layout system. Every page composes from these numbers; a page
// that needs a different one is wrong, not special. The full write-up, with
// the reasons, is in niramaya-docs.
//
// TYPE RAMP (roles, not sizes; the helpers live in KitType)
//   page title     Bricolage 800, 34          KitPageTitle
//   page meta      Geist 15, dim2, one line   KitPageTitle(meta:)
//   section title  Bricolage 800, 22          KitSectionHead (caption on the right)
//   card title     Bricolage 800, 20          KitPanelTitle, tile titles
//   body           Geist 15                   NirType.body
//   row name       Geist 500, 15              rows
//   secondary      Geist 13.5, dim2           captions, row sub-lines
//   data caption   Geist Mono caps 11         KitDataCaption (next to a figure only)
//
// FIGURES (Geist Mono 500)
//   L   hero       34                         the subject of a hero card or stage
//   M   tile       20                         tiles, figure strips, panel leads
//   S   row        16                         every list row
//
// SPACE
//   gutter 16 · section gap 32 · heading to content 12 · stack gap 12
//   (panels in a section, tiles in a grid) · container padding 18 ·
//   inner gap 12 · inner window padding 12 · row min height 56
//
// RADIUS   container 22 · inside a container 14 · controls Capsule
//
// GRIDS    tiles side by side share a height (`.kitEqualHeights()`); tiles of
//          one role share one fixed height ((a fixed height) for the
//          2 by 2 tiles); colour-field tiles never size to their text.
enum KitLayout {
    /// Left and right margin of every page, list and sheet.
    static let gutter: CGFloat = 16
    /// Between sections of a page.
    static let sectionGap: CGFloat = 32
    /// From a section title down to its content.
    static let headGap: CGFloat = 12
    /// Between panels in one section, and between tiles in a grid.
    static let stackGap: CGFloat = 12
    /// Inside every container: panel, colour field, ink stage, hero card.
    static let panelPadding: CGFloat = NirSpace.panel
    /// Between blocks inside a container.
    static let innerGap: CGFloat = 12
    /// Inside a window or inner tile placed in a container.
    static let innerPadding: CGFloat = 12
    /// The page title's distance below the navigation bar.
    static let titleTop: CGFloat = 4
    /// From the page title block to the first section.
    static let titleGap: CGFloat = 22
}

/// The four figure rungs. A figure's size says its role; two figures with the
/// same role on two pages are the same size.
enum KitFigure {
    /// The subject of a hero card or ink stage (a balance, an amount to file).
    static let hero: CGFloat = 34
    /// A tile, a figure strip column, a panel's lead number.
    static let tile: CGFloat = 20
    /// A list row.
    static let row: CGFloat = 16
}
