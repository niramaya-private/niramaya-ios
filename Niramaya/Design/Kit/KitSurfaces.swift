import SwiftUI

// Surfaces: the soft white panel, the dark ink stage, and the colour
// field. One radius per level of nesting; a panel never holds another panel.
//
// All three share the container rules (see KitLayout): radius 22, padding 18.
// Inside a tile row (`.kitEqualHeights()` on an HStack, `.kitStretchTiles()`
// on a Grid) they fill the row's height, so cards side by side always match;
// content stays at the top leading corner.

// MARK: - Panel

/// The web's `Panel`: `surface` ground, a 1pt `rule` hairline, radius 22, no
/// shadow. Padding is 18 on a phone (the web's `max-sm:p-18`).
struct KitPanel<Content: View>: View {
    var padding: CGFloat = KitLayout.panelPadding
    var radius: CGFloat = NirRadius.panel
    @ViewBuilder var content: Content

    init(padding: CGFloat = KitLayout.panelPadding, radius: CGFloat = NirRadius.panel, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.radius = radius
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .kitTileFrame()
            .background(NirColor.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(NirColor.rule, lineWidth: 1)
            )
    }
}

// MARK: - Ink stage

// MARK: - Colour field

/// A colour field: a large tile or hero card. The fill is the same in both
/// themes; everything on it is ink (`onField`)
/// at full strength, never dim grey (low contrast on amber and blue). The
/// content is rendered in the light palette so `NirColor.ink` resolves to
/// near-black on the field in dark mode too.
struct ColorField<Content: View>: View {
    let fill: Color
    var padding: CGFloat = KitLayout.panelPadding
    var radius: CGFloat = NirRadius.panel
    @ViewBuilder var content: Content

    init(_ fill: Color, padding: CGFloat = KitLayout.panelPadding, radius: CGFloat = NirRadius.panel, @ViewBuilder content: () -> Content) {
        self.fill = fill
        self.padding = padding
        self.radius = radius
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .kitTileFrame()
            .foregroundStyle(NirColor.onField)
            .environment(\.colorScheme, .light)
            .background {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                shape.fill(fill)
            }
    }
}

/// A cream window inside a colour field, so dots and bars on it never
/// vanish into the field (design-system section 5).
struct FieldWindow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(KitLayout.innerPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0xFAF5F2), in: RoundedRectangle(cornerRadius: NirRadius.tile, style: .continuous))
            .environment(\.colorScheme, .light)
    }
}

// MARK: - Hairline and dashed add row

/// A dashed full-width slot that adds something: a plus in a hairline circle, a title, an optional detail.
struct KitAddSlot: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    var symbol = "plus"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(NirColor.line, lineWidth: 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ui(15, .uiStrong))
                    if let detail {
                        Text(detail).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(NirColor.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(
                RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous)
                    .strokeBorder(NirColor.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.kitPress)
    }
}

/// A 1pt `rule` divider.
struct KitHairline: View {
    var body: some View {
        Rectangle().fill(NirColor.rule).frame(height: 1)
    }
}

// MARK: - Equal-height tile rows

private struct KitStretchKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Set by a tile row: surfaces inside fill the height offered to them.
    var kitStretch: Bool {
        get { self[KitStretchKey.self] }
        set { self[KitStretchKey.self] = newValue }
    }
}

private struct KitTileFrame: ViewModifier {
    @Environment(\.kitStretch) private var stretch
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: stretch ? .infinity : nil, alignment: .topLeading)
    }
}

extension View {
    /// The container frame: full width, and the row's full height inside a tile row.
    func kitTileFrame() -> some View { modifier(KitTileFrame()) }

    /// For an HStack of tiles: every panel, field or stage in it takes the
    /// height of the tallest, so side-by-side cards always match.
    func kitEqualHeights() -> some View {
        environment(\.kitStretch, true).fixedSize(horizontal: false, vertical: true)
    }

    /// For a Grid or LazyVGrid of tiles: each tile fills its row's height.
    func kitStretchTiles() -> some View {
        environment(\.kitStretch, true)
    }
}

// MARK: - Waves

// MARK: - Sliding segments
