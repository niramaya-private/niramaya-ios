import SwiftUI
import Charts

// Phase 60: the layered surface language. A container is a surface with a hairline and one soft shadow (light)
// or a lit top edge (dark). The hero is always deep pine. Charts are Swift Charts. One sheet pattern for every
// detail view. Nothing here holds a sample value: each piece draws what it is given and a missing value is a gap.

// MARK: - Layered surface

/// Surface fill, a lit top edge, a hairline and one soft shadow. The one look of every container.
struct NirCardGround: ViewModifier {
    var tint: Color?
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(tint ?? NirColor.surface)
                    if tint == nil {
                        shape.fill(LinearGradient(colors: [NirColor.ink.opacity(scheme == .dark ? 0.06 : 0), .clear], startPoint: .top, endPoint: .center))
                    }
                }
                .shadow(color: .black.opacity(tint == nil ? (scheme == .dark ? 0.35 : 0.06) : 0), radius: 16, y: 8)
                .shadow(color: .black.opacity(tint == nil && scheme == .light ? 0.04 : 0), radius: 1, y: 1)
            }
            .overlay(shape.strokeBorder(tint == nil ? NirColor.rule : Color.clear, lineWidth: 1))
    }
}

extension View {
    /// The layered container look at a given radius.
    func nirLayered(radius: CGFloat = NirRadius.panel) -> some View {
        modifier(NirLayeredGround(radius: radius))
    }
}

private struct NirLayeredGround: ViewModifier {
    var radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(NirColor.surface)
                    shape.fill(LinearGradient(colors: [NirColor.ink.opacity(scheme == .dark ? 0.06 : 0), .clear], startPoint: .top, endPoint: .center))
                }
                .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.06), radius: 16, y: 8)
                .shadow(color: .black.opacity(scheme == .light ? 0.04 : 0), radius: 1, y: 1)
            }
            .overlay(shape.strokeBorder(NirColor.rule, lineWidth: NirStroke.hair))
    }
}

// MARK: - Hero card

/// The strong card at the top of Today: deep pine with a lit corner, a mint glow and a hairline that catches the light.
/// Everything inside is drawn in `stageInk` and `stageDim`.
struct NirHero<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(NirColor.stageInk)
            .environment(\.colorScheme, .dark)
            .background {
                ZStack {
                    LinearGradient(colors: [NirColor.stageLift, NirColor.stage], startPoint: .topLeading, endPoint: .bottomTrailing)
                    RadialGradient(colors: [NirColor.glow.opacity(0.28), .clear], center: .topTrailing, startRadius: 0, endRadius: 280)
                    RadialGradient(colors: [NirColor.glow.opacity(0.10), .clear], center: .bottomLeading, startRadius: 0, endRadius: 200)
                }
                .clipShape(shape)
                .shadow(color: NirColor.stage.opacity(0.35), radius: 22, y: 12)
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

// MARK: - Ring

/// A progress ring with a gradient stroke, round caps and a spring fill from zero. `progress` is 0 to 1.
struct NirRing<Center: View>: View {
    let progress: Double
    var size: CGFloat = 84
    var lineWidth: CGFloat = 9
    var track: Color = NirColor.fillQuiet
    var tint: Color = NirColor.accent
    var lit: Color?
    @ViewBuilder var center: Center
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.0001, min(1, shown)))
                .stroke(AngularGradient(colors: [tint, lit ?? tint], center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.05, shown))),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0 ? 1 : 0)
            center
        }
        .frame(width: size, height: size)
        .onAppear { set(progress) }
        .onChange(of: progress) { _, p in set(p) }
    }

    private func set(_ p: Double) {
        if reduce { withAnimation(.easeOut(duration: 0.2)) { shown = p } }
        else { withAnimation(.nirSpring(duration: 0.8, bounce: 0.15)) { shown = p } }
    }
}

// MARK: - Charts

/// A smooth line with a soft area under it for real readings, oldest first. A nil is a gap: the line breaks
/// there and nothing is drawn or joined. Fewer than two known points is a dashed Unknown line.
struct NirSpark: View {
    var points: [Double?]
    var tint: Color = NirColor.accent
    var height: CGFloat = 52
    var area = true
    var onDark = false

    private struct P: Identifiable { let id: Int; let y: Double; let seg: Int }

    private var rows: [P] {
        var seg = 0, out: [P] = [], prevNil = false
        for (i, v) in points.enumerated() {
            guard let v else { if !out.isEmpty { prevNil = true }; continue }
            if prevNil { seg += 1; prevNil = false }
            out.append(P(id: i, y: v, seg: seg))
        }
        return out
    }

    var body: some View {
        let r = rows
        if r.count < 2 {
            HStack(spacing: 8) {
                Capsule().strokeBorder(onDark ? NirColor.stageDim : NirColor.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])).frame(height: 1)
            }.frame(height: height).accessibilityHidden(true)
        } else {
            let lo = r.map(\.y).min() ?? 0, hi = r.map(\.y).max() ?? 1
            let pad = max((hi - lo) * 0.18, 0.5)
            Chart {
                ForEach(r) { p in
                    if area {
                        AreaMark(x: .value("i", p.id), yStart: .value("base", lo - pad), yEnd: .value("v", p.y), series: .value("s", p.seg))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.32), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    }
                    LineMark(x: .value("i", p.id), y: .value("v", p.y), series: .value("s", p.seg))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(tint)
                }
                if let last = r.last {
                    PointMark(x: .value("i", last.id), y: .value("v", last.y)).symbolSize(46).foregroundStyle(tint)
                }
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: (lo - pad)...(hi + pad))
            .chartXScale(domain: 0...(max(points.count - 1, 1)))
            .chartLegend(.hidden)
            .frame(height: height)
            .accessibilityHidden(true)
        }
    }
}

/// Seven rounded bars, oldest first. A nil is a day with nothing on file: no bar, only a dim tick. Today's bar is full strength.
struct NirBars: View {
    var values: [Double?]
    var tint: Color = NirColor.accent
    var height: CGFloat = 56
    var onDark = false

    private struct B: Identifiable { let id: Int; let y: Double? }

    var body: some View {
        let rows = values.enumerated().map { B(id: $0.offset, y: $0.element) }
        let hi = max(values.compactMap { $0 }.max() ?? 1, 1)
        Chart(rows) { b in
            if let y = b.y {
                BarMark(x: .value("d", String(b.id)), y: .value("v", y), width: .ratio(0.62))
                    .cornerRadius(5)
                    .foregroundStyle(b.id == rows.count - 1 ? tint : tint.opacity(0.38))
            } else {
                BarMark(x: .value("d", String(b.id)), y: .value("v", hi * 0.04), width: .ratio(0.62))
                    .cornerRadius(2)
                    .foregroundStyle((onDark ? NirColor.stageDim : NirColor.line).opacity(0.7))
            }
        }
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .chartXScale(domain: rows.map { String($0.id) })
        .chartYScale(domain: 0...(hi * 1.08))
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Metric tile

/// A small card: icon and name, a hero number with its unit, and a chart or a dash. The value is whatever the API
/// returned; nil is a dash and the word Unknown, never a zero.
struct NirMetricTile<ChartBody: View>: View {
    let icon: String
    let title: LocalizedStringKey
    var value: String?
    var unit: LocalizedStringKey?
    var detail: String?
    var action: (() -> Void)?
    @ViewBuilder var chart: ChartBody

    var body: some View {
        let inner = VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(NirColor.accent).accessibilityHidden(true)
                Text(title).font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: value ?? "\u{2013}").font(.nir(.mono, size: 30, relativeTo: .title)).foregroundStyle(value == nil ? NirColor.dim : NirColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                if value != nil, let unit { Text(unit).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(1) }
            }
            if let detail { Text(verbatim: detail).font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2).lineLimit(2) }
            else if value == nil { Text("state.unknown").font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2) }
            Spacer(minLength: 0)
            chart
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .nirLayered()
        .accessibilityElement(children: .combine)
        if let action {
            Button { Haptic.selection(); action() } label: { inner }.buttonStyle(.kitPress)
        } else { inner }
    }
}

// MARK: - Loading

/// A pulsing placeholder block for a loading card. Opacity only; still under Reduce Motion.
struct NirShimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var on = false
    func body(content: Content) -> some View {
        content.opacity(reduce ? 0.7 : (on ? 1 : 0.5))
            .onAppear { guard !reduce else { return }; withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { on = true } }
    }
}

extension View { func nirShimmer() -> some View { modifier(NirShimmer()) } }

/// A card-shaped skeleton of a given height.
struct NirSkeletonCard: View {
    var height: CGFloat = 120
    var body: some View {
        RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).fill(NirColor.wash)
            .frame(maxWidth: .infinity).frame(height: height).nirShimmer().accessibilityHidden(true)
    }
}

// MARK: - Bottom sheet

private struct SheetHeightKey: EnvironmentKey { static let defaultValue: Binding<CGFloat>? = nil }
extension EnvironmentValues {
    var nirSheetHeight: Binding<CGFloat>? {
        get { self[SheetHeightKey.self] }
        set { self[SheetHeightKey.self] = newValue }
    }
}

/// The ONE bottom-sheet pattern. Opens at the height of its content (or medium until it is measured), drags up to
/// large, with a grabber, a rounded top, and a material backdrop that lets the page show through. Content reports
/// its height with `nirSheetFit()`.
private struct NirSheetHost<Body: View>: View {
    let content: Body
    var detents: Set<PresentationDetent>?
    @State private var measured: CGFloat = 0

    private var resolved: Set<PresentationDetent> {
        if let detents { return detents }
        return measured > 0 ? [.height(measured), .large] : [.medium, .large]
    }

    var body: some View {
        content
            .environment(\.nirSheetHeight, $measured)
            .presentationDetents(resolved)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
            .presentationBackground { ZStack { Rectangle().fill(.regularMaterial); NirColor.surface.opacity(0.55) } }
            .presentationBackgroundInteraction(.disabled)
    }
}

extension View {
    func nirSheet<Item: Identifiable, C: View>(item: Binding<Item?>, detents: Set<PresentationDetent>? = nil, @ViewBuilder content: @escaping (Item) -> C) -> some View {
        sheet(item: item) { NirSheetHost(content: content($0), detents: detents) }
    }
    func nirSheet<C: View>(isPresented: Binding<Bool>, detents: Set<PresentationDetent>? = nil, @ViewBuilder content: @escaping () -> C) -> some View {
        sheet(isPresented: isPresented) { NirSheetHost(content: content(), detents: detents) }
    }
    /// Reports this view's natural height to the enclosing `nirSheet`, so the sheet opens exactly that tall.
    func nirSheetFit(extra: CGFloat = 0) -> some View { modifier(NirSheetFit(extra: extra)) }
}

private struct NirSheetFit: ViewModifier {
    var extra: CGFloat
    @Environment(\.nirSheetHeight) private var binding
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { binding?.wrappedValue = $0 + extra }
    }
}

// MARK: - Hero buttons

/// Buttons on the deep pine hero: the primary is the mint glow with pine text, the secondary a translucent wash.
struct HeroButton: ButtonStyle {
    var primary: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduce

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(16, .uiStrong, relativeTo: .callout))
            .foregroundStyle(primary ? NirColor.stage : NirColor.stageInk)
            .padding(.horizontal, 16)
            .frame(minHeight: 50)
            .background(primary ? NirColor.glow : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: NirMotion.press), value: configuration.isPressed)
    }
}
