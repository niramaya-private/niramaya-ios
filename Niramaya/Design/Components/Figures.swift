import SwiftUI

/// Fits an arbitrary rung to the width it is given, by measuring it at its
/// natural size and scaling down. Every OTHER rung in `NirType` scales via
/// `Font.custom(_:size:relativeTo:)`, which respects `minimumScaleFactor`
/// directly. `figure1` and `figure2` do not: they are set with
/// `scales: false` (they already sit far above any legibility floor, and the
/// web's own container-query sizing shrinks them by width rather than by
/// growing with Dynamic Type), which routes through `Font.custom(_:fixedSize:)`
/// — and text in a FIXED-SIZE custom font ignores `minimumScaleFactor`
/// entirely. Without this wrapper a realistic amount at the 108pt rung simply
/// runs off the panel: ₹8,450 alone is already about 389pt wide against a
/// roughly 310pt phone panel. `FigurePrimary`/`FigureSecondary` are the only
/// intended callers; `minScale` is 0.3 for the 108pt rung and 0.4 for the 52pt
/// one.
struct ShrinkToFit<Content: View>: View {
    let minScale: CGFloat
    let alignment: Alignment
    @ViewBuilder let content: Content

    @State private var natural: CGSize = .zero
    @State private var available: CGFloat = 0

    private var scale: CGFloat {
        guard natural.width > 0, available > 0 else { return 1 }
        return max(minScale, min(1, available / natural.width))
    }

    var body: some View {
        // `GeometryReader` is greedy on both axes, so it is never itself
        // widened by what is inside it: that is what "available" comes from.
        // Measuring available width off the content's own frame instead would
        // feed the oversized figure straight back in as "available", and the
        // panel would grow to fit the number instead of the number shrinking
        // to fit the panel.
        GeometryReader { geo in
            content
                // `.fixedSize()` asks for the size the rung actually wants,
                // with no proposal squeezing it: that natural size is what
                // the scale is computed from.
                .fixedSize()
                .background(
                    GeometryReader { inner in
                        Color.clear.preference(key: FigureNaturalSizeKey.self, value: inner.size)
                    }
                )
                .scaleEffect(scale, anchor: unitAnchor)
                .frame(width: geo.size.width, alignment: alignment)
                .onAppear { available = geo.size.width }
                .onChange(of: geo.size.width) { _, width in available = width }
        }
        .frame(height: natural.height * scale)
        .onPreferenceChange(FigureNaturalSizeKey.self) { natural = $0 }
    }

    private var unitAnchor: UnitPoint {
        switch alignment {
        case .trailing: return .topTrailing
        case .center: return .top
        default: return .topLeading
        }
    }
}

private struct FigureNaturalSizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

/// A figure in the big mono rung (`NirType.figure1`), shrunk to its panel
/// rather than truncated: half a number with an ellipsis is a wrong number.
struct HeroFigure: View {
    let text: String
    var tone: Color = NirColor.ink
    var style: NirTextStyle = NirType.figure1

    var body: some View {
        ShrinkToFit(minScale: 0.3, alignment: .leading) {
            Text(text)
                .nirType(style)
                .monospacedDigit()
                .foregroundStyle(tone)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(Text(text))
    }
}
