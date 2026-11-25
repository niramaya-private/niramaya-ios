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

/// The web's `ink-stage`: a dark block inside a light page (net worth, the
/// Accounts banner, the Tax duel). Everything inside reads its colours from
/// the dark palette, exactly as the web remaps the page tokens to the rail
/// tokens, so text, hairlines, chips and figures need no per-element colours.
/// In dark mode the stage sits below the page with a hairline round it.
struct InkStage<Content: View>: View {
    var padding: CGFloat = KitLayout.panelPadding
    var radius: CGFloat = NirRadius.panel
    /// Slow, pale wavy lines drifting over the dark field.
    var waves = false
    @ViewBuilder var content: Content

    init(padding: CGFloat = KitLayout.panelPadding, radius: CGFloat = NirRadius.panel, waves: Bool = false, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.radius = radius
        self.waves = waves
        self.content = content()
    }

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content
            .padding(padding)
            .kitTileFrame()
            .environment(\.colorScheme, .dark)
            .background {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                shape.fill(NirColor.stage)
                if waves { WavyLines(strength: 0.7).clipShape(shape) }
            }
            .overlay {
                if scheme == .dark {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(NirColor.rule, lineWidth: 1)
                }
            }
    }
}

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
    /// Slow, pale wavy lines drifting over the field.
    var waves = false
    @ViewBuilder var content: Content

    init(_ fill: Color, padding: CGFloat = KitLayout.panelPadding, radius: CGFloat = NirRadius.panel, @ViewBuilder content: () -> Content) {
        self.fill = fill
        self.padding = padding
        self.radius = radius
        self.content = content()
    }

    init(_ fill: Color, padding: CGFloat = KitLayout.panelPadding, radius: CGFloat = NirRadius.panel, waves: Bool, @ViewBuilder content: () -> Content) {
        self.init(fill, padding: padding, radius: radius, content: content)
        self.waves = waves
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
                if waves { WavyLines().clipShape(shape) }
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

/// Layered waves drifting slowly across a colour field: pale strokes in a
/// lighter tint of the field, each the sum of two sines so no two bends look
/// alike, with a few faint swells filled underneath for depth. A wave takes
/// ten to twenty seconds to pass. Held still with Reduce Motion, and drawn
/// only while the view is on screen.
struct WavyLines: View {
    var lines = 8
    var tint = Color.white
    /// Scales every stroke and swell: 1 on a bright field, less on a dark one.
    var strength = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            canvas(time: 0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                canvas(time: context.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func canvas(time: Double) -> some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            for index in 0..<lines {
                let n = Double(index)
                let baseline = size.height * ((n + 0.5) / Double(lines))
                let direction: Double = index.isMultiple(of: 2) ? 1 : -1
                // Two harmonics, drifting at different slow paces.
                let a1 = size.height * (0.045 + 0.02 * Double(index % 3))
                let a2 = size.height * (0.02 + 0.012 * Double(index % 2))
                let k1 = 2 * Double.pi / (size.width * (0.7 + 0.2 * Double(index % 4)))
                let k2 = 2 * Double.pi / (size.width * (0.28 + 0.07 * Double(index % 3)))
                let p1 = time * direction * (0.38 + 0.07 * Double(index % 3)) + n * 1.3
                let p2 = -time * direction * (0.55 + 0.05 * Double(index % 2)) + n * 2.1
                // The whole line also breathes up and down a little.
                let bob = size.height * 0.012 * sin(time * 0.3 + n)

                func y(_ x: Double) -> Double {
                    baseline + bob + a1 * sin(k1 * x + p1) + a2 * sin(k2 * x + p2)
                }

                var path = Path()
                var x = -4.0
                path.move(to: CGPoint(x: x, y: y(x)))
                while x <= size.width + 4 {
                    x += 5
                    path.addLine(to: CGPoint(x: x, y: y(x)))
                }

                if index % 3 == 0 {
                    var swell = path
                    swell.addLine(to: CGPoint(x: size.width + 4, y: size.height + 4))
                    swell.addLine(to: CGPoint(x: -4, y: size.height + 4))
                    swell.closeSubpath()
                    context.fill(swell, with: .color(tint.opacity(0.07 * strength)))
                }
                let alpha = (0.16 + 0.07 * Double(index % 4)) * strength
                let weight = 1.2 + 0.5 * Double(index % 3)
                context.stroke(path, with: .color(tint.opacity(alpha)), style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .drawingGroup()
    }
}

// MARK: - Sliding segments

/// A track with one thumb that slides to the chosen option and takes its
/// colour on the way (money out ink, money in green), instead of one pill
/// fading out as another fades in. With Reduce Motion it changes at once.
struct SlidingSegments<Value: Hashable>: View {
    struct Option {
        let value: Value
        let title: String
        var symbol: String?
        var fill: Color = NirColor.ink
        var ink: Color = NirColor.background
    }

    let label: String
    @Binding var selection: Value
    let options: [Option]
    var height: CGFloat = 44
    var onPick: () -> Void = {}

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var index: Int { options.firstIndex { $0.value == selection } ?? 0 }

    var body: some View {
        let current = options.isEmpty ? nil : options[index]
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { offset, option in
                let on = offset == index
                Button {
                    guard !on else { return }
                    withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.34)) { selection = option.value }
                    onPick()
                } label: {
                    Group {
                        if let symbol = option.symbol { Label(option.title, systemImage: symbol) } else { Text(option.title) }
                    }
                    .font(.ui(15, .uiStrong, relativeTo: .body))
                    .foregroundStyle(on ? option.ink : NirColor.dim2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: height)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .background(alignment: .leading) {
            GeometryReader { proxy in
                let width = proxy.size.width / CGFloat(max(1, options.count))
                Capsule()
                    .fill(current?.fill ?? NirColor.ink)
                    .frame(width: width, height: proxy.size.height)
                    .offset(x: width * CGFloat(index))
            }
        }
        .padding(4)
        .background(NirColor.wash, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
