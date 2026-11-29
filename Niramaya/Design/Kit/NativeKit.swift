import SwiftUI
import UIKit

// MARK: - Type helpers

extension Font {
    /// Fraunces, the serif display face.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        // Fraunces SemiBold: page titles, section headings, panel titles.
        // It grows with Dynamic Type up to 1.25x (none from 80pt, where a
        // figure is already far past any floor and fits its box by shrinking).
        let scaled = UIFontMetrics(forTextStyle: style.uiStyle).scaledValue(for: size)
        let cap: CGFloat = size >= 80 ? 1.0 : 1.25
        return .nirFixed(.display, size: min(scaled, size * cap))
    }

    /// Geist for text. `face` picks the weight: `.ui`, `.uiMedium`, `.uiStrong`.
    static func ui(_ size: CGFloat, _ face: NirFontFace = .ui, relativeTo style: Font.TextStyle = .body) -> Font {
        .nir(face, size: size, relativeTo: style)
    }

    /// Geist Mono: tabular figures for every number. Below 12.5pt a figure is
    /// Geist with tabular digits instead: mono that small reads as code.
    static func figure(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        if size < 12.5 { return .nir(.ui, size: 12.5, relativeTo: style).monospacedDigit() }
        return .nir(.mono, size: size, relativeTo: style)
    }
}

extension Font.TextStyle {
    var uiStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

// MARK: - Surfaces

extension View {
    /// A content surface on the cream canvas: the panel fill held by a rule hairline.
    func nativeCard(radius: CGFloat = NirRadius.panel) -> some View {
        nirLayered(radius: radius)
    }
}

// MARK: - Motion helpers

/// Reduce Motion means fewer and gentler, not zero: every animation becomes a short ease-out.
struct CalmMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction { [reduceMotion] transaction in
            if reduceMotion, transaction.animation != nil {
                transaction.animation = .easeOut(duration: 0.2)
            }
        }
    }
}

/// Lead, detail and trailing in one row, stacked at accessibility text sizes.
struct AdaptiveRow<Lead: View, Detail: View, Trail: View>: View {
    var spacing: CGFloat = 14
    @ViewBuilder var lead: Lead
    @ViewBuilder var detail: Detail
    @ViewBuilder var trail: Trail
    var body: some View {
        // Always one line of icon, words, value: at large sizes the words wrap instead of the icon and the chevron stacking above them.
        HStack(spacing: spacing) {
            lead
            detail.layoutPriority(1)
            Spacer(minLength: 6)
            trail.fixedSize(horizontal: true, vertical: false)
        }
    }
}
