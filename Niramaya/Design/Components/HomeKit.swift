import SwiftUI

// The shared pieces of the home, medicines, care, messages and more screens.
// v3 (spec 0039). Spacing: 16 gutter, 24 between sections, 12 inside a card. Flat: neutral paper, white groups with a hairline, radius 12, no shadows, no tinted blobs.

enum HomeLayout {
    /// Between the titled sections of a page.
    static let sectionGap: CGFloat = 24
    /// Inside a card, between its parts.
    static let inner: CGFloat = 12
}

// MARK: - Card

/// The one white group: hairline, radius 12, 16 inside. Prefer `NirGroup` (rows with dividers) over a card per item. A tint turns it into a soft field (the hero, a highlighted row).
struct NirCard<Content: View>: View {
    var tint: Color?
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(NirCardGround(tint: tint))
    }
}

// MARK: - Section header

/// A serif title, an optional count or caption, and an optional "See all" action. Every titled block starts with one.
struct SectionHeader: View {
    let title: LocalizedStringKey
    var caption: String?
    var action: LocalizedStringKey?
    var perform: (() -> Void)?

    init(_ title: LocalizedStringKey, caption: String? = nil, action: LocalizedStringKey? = nil, perform: (() -> Void)? = nil) {
        self.title = title; self.caption = caption; self.action = action; self.perform = perform
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let caption { Text(verbatim: caption).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).lineLimit(1) }
            if let action, let perform {
                Button { Haptic.selection(); perform() } label: { Text(action).font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.pine2).frame(minHeight: 44).padding(.leading, 12).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            }
        }
    }
}

/// A titled block: the header, then 12 down, the content.
struct HomeSection<Content: View>: View {
    let header: SectionHeader
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: HomeLayout.inner) { header; content }
    }
}

// MARK: - Progress ring

struct ProgressRing<Center: View>: View {
    let progress: Double
    var size: CGFloat = 72
    var lineWidth: CGFloat = 6
    @ViewBuilder var center: Center
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        ZStack {
            Circle().stroke(NirColor.fillQuiet, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(NirColor.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .opacity(progress > 0 ? 1 : 0)
                .animation(reduce ? nil : .smooth(duration: 0.25), value: progress)
            center
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Tile row

/// Equal-width tiles side by side. At accessibility text sizes they wrap into rows of `wide` so nothing runs off the screen.
struct TileRow<Content: View>: View {
    var wide = 2
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var size
    var body: some View { TileLayout(columns: size.isAccessibilitySize ? wide : 0) { content } }
}

struct TileLayout: Layout {
    var spacing: CGFloat = 10
    /// 0 means every tile in one row.
    var columns = 0

    private func cols(_ n: Int) -> Int { columns == 0 ? max(1, n) : min(columns, max(1, n)) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let c = cols(subviews.count); let w = proposal.width ?? 320
        let cw = (w - spacing * CGFloat(c - 1)) / CGFloat(c)
        let rows = stride(from: 0, to: subviews.count, by: c).map { r in subviews[r..<min(r + c, subviews.count)].map { $0.sizeThatFits(ProposedViewSize(width: cw, height: nil)).height }.max() ?? 0 }
        return CGSize(width: w, height: rows.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let c = cols(subviews.count)
        let cw = (bounds.width - spacing * CGFloat(c - 1)) / CGFloat(c)
        var y = bounds.minY
        for r in stride(from: 0, to: subviews.count, by: c) {
            let row = subviews[r..<min(r + c, subviews.count)]
            let h = row.map { $0.sizeThatFits(ProposedViewSize(width: cw, height: nil)).height }.max() ?? 0
            for (i, v) in row.enumerated() { v.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (cw + spacing), y: y), proposal: ProposedViewSize(width: cw, height: h)) }
            y += h + spacing
        }
    }
}

// MARK: - Quick action tile

/// One of four equal tiles: an icon in a mint disc, one short label, an optional count dot (pine, never red).
struct QuickActionTile: View {
    let icon: String
    let title: LocalizedStringKey
    var badge: Int = 0
    var id: String?
    let action: () -> Void

    var body: some View {
        Button { Haptic.selection(); action() } label: {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon).font(.system(size: 20, weight: .regular)).foregroundStyle(NirColor.accent)
                        .frame(width: 44, height: 36).accessibilityHidden(true)
                    if badge > 0 {
                        Text(verbatim: badge > 9 ? "9+" : "\(badge)").font(.figure(11, relativeTo: .caption2)).foregroundStyle(NirColor.onAccent)
                            .frame(minWidth: 18, minHeight: 18).padding(.horizontal, 2).background(NirColor.pine, in: Capsule())
                            .overlay(Capsule().strokeBorder(NirColor.surface, lineWidth: 2)).offset(x: 6, y: -4).accessibilityHidden(true)
                    }
                }
                Text(title).font(.ui(13, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
            }
            .padding(.vertical, 12).padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.tile + 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NirRadius.tile + 4, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.kitPress)
        .accessibilityValue(badge > 0 ? Text(verbatim: "\(badge)") : Text(verbatim: ""))
        .accessibilityIdentifier(id ?? "")
    }
}

// MARK: - Stat tile

/// A figure with a name and a unit. No value is a dash with "Unknown": never zero, never green.
struct StatTile: View {
    let icon: String
    let title: LocalizedStringKey
    var value: String?
    var unit: LocalizedStringKey?
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                Text(title).font(.ui(13, .uiMedium, relativeTo: .footnote)).lineLimit(1).minimumScaleFactor(0.8)
            }.foregroundStyle(NirColor.dim2)
            Spacer(minLength: 0)
            if let value {
                Text(verbatim: value).font(.figure(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).lineLimit(1).minimumScaleFactor(0.6)
                if let unit { Text(unit).font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2).lineLimit(1) }
            } else {
                Text(verbatim: "\u{2013}").font(.figure(22, relativeTo: .title3)).foregroundStyle(NirColor.dim)
                Text("state.unknown").font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.tile + 4, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NirRadius.tile + 4, style: .continuous).strokeBorder(NirColor.rule, style: StrokeStyle(lineWidth: 1, dash: value == nil ? [4, 4] : [])))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(value.map { v in Text(verbatim: v) } ?? Text("state.unknown"))
    }
}

// MARK: - Times of day

enum DayPart: Int, CaseIterable, Identifiable {
    case morning, afternoon, evening, night
    var id: Int { rawValue }
    var key: LocalizedStringKey { switch self { case .morning: "daypart.morning"; case .afternoon: "daypart.afternoon"; case .evening: "daypart.evening"; case .night: "daypart.night" } }
    var icon: String { switch self { case .morning: "sunrise"; case .afternoon: "sun.max"; case .evening: "sunset"; case .night: "moon" } }
    static func of(_ d: Date) -> DayPart {
        let h = Calendar.current.component(.hour, from: d)
        return h < 12 ? .morning : (h < 17 ? .afternoon : (h < 21 ? .evening : .night))
    }
}

/// A small label above a group of rows: icon and name of the time of day.
struct DayPartLabel: View {
    let part: DayPart
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: part.icon).font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
            Text(part.key).font(.ui(13, .uiStrong, relativeTo: .footnote))
        }
        .foregroundStyle(NirColor.dim2).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Timeline row (a dose)

enum DoseMark { case taken, pending, overdue, skipped }

/// One dose: a check circle (taken is filled mint, overdue dashed with a word, skipped a dash), name and time. Tap to mark taken.
struct TimelineRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicSize
    let mark: DoseMark
    let title: String
    let time: String
    var subtitle: String?
    var onToggle: (() -> Void)?
    var onOpen: (() -> Void)?
    @State private var drawn = false
    @Environment(\.nirSwiping) private var swiping
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        HStack(spacing: 4) {
            Button { if !swiping { onToggle?() } } label: { circle.frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.kitPress).allowsHitTesting(mark == .pending || mark == .overdue)
                .accessibilityLabel(Text(verbatim: title)).accessibilityValue(Text(LocalizedStringKey(valueKey)))
                .accessibilityHint(mark == .pending || mark == .overdue ? Text(L.t("dose.mark_taken_named", title)) : Text(verbatim: ""))
                .accessibilityAddTraits(mark == .taken ? .isSelected : [])
            Button { if !swiping { onOpen?() } } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(mark == .taken || mark == .skipped ? NirColor.dim2 : NirColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if let subtitle { Text(verbatim: subtitle).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                        if dynamicSize.isAccessibilitySize { trailing }
                    }
                    Spacer(minLength: 4)
                    if !dynamicSize.isAccessibilitySize { trailing }
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.kitPress).allowsHitTesting(onOpen != nil)
        }
        .padding(.vertical, 6).frame(minHeight: 56)
        .animation(reduce ? nil : .spring(duration: 0.35, bounce: 0.4), value: mark)
        .onChange(of: mark) { _, m in
            if m == .taken { drawn = false; withAnimation(reduce ? nil : .easeOut(duration: 0.28).delay(0.08)) { drawn = true } } else { drawn = false }
        }
        .onAppear { drawn = (mark == .taken) }
    }

    private var valueKey: String { switch mark { case .taken: "dose.taken"; case .overdue: "dose.missed"; case .skipped: "dose.skipped"; case .pending: "dose.later" } }

    @ViewBuilder private var circle: some View {
        ZStack {
            switch mark {
            case .taken:
                Circle().fill(NirColor.accent).frame(width: 28, height: 28).transition(.scale(scale: 0.6).combined(with: .opacity))
                CheckStroke().trim(from: 0, to: drawn ? 1 : 0).stroke(NirColor.onAccent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .frame(width: 12, height: 9).accessibilityHidden(true)
            case .overdue: Circle().strokeBorder(NirColor.ink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 28, height: 28)
            case .skipped:
                Circle().strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 28, height: 28)
                Image(systemName: "minus").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.dim)
            case .pending: Circle().strokeBorder(NirColor.line, lineWidth: 1.5).frame(width: 28, height: 28)
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        switch mark {
        // Not taken yet is said once above the list (see TodayView); the row only keeps its dashed circle and its time.
        case .overdue: Text(verbatim: time).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
        case .skipped: Text("dose.skipped").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
        case .taken: Text(verbatim: time).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
        case .pending: Text(verbatim: time).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
        }
    }
}

/// A check mark as a path, so it can be drawn with `trim`.
struct CheckStroke: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.1))
        p.addLine(to: CGPoint(x: r.width * 0.38, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

// MARK: - List row

/// The one list row: 56 high at least, a leading icon disc (or any leading view), title, subtitle, a trailing chip or chevron.
/// An unread row has a pine dot, a bold title and a soft tint.
struct ListRow<Leading: View, Trailing: View>: View {
    var title: Text
    var subtitle: Text?
    var unread = false
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                title.font(.ui(16, unread ? .uiStrong : .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if let subtitle { subtitle.font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
            if unread { Circle().fill(NirColor.accent).frame(width: 8, height: 8).accessibilityHidden(true) }
            trailing
        }
        .padding(.vertical, 10).frame(minHeight: 56).contentShape(Rectangle())
    }
}

/// The leading glyph of a ListRow (v3: a plain SF Symbol, no disc; `fill` is ignored and kept for call sites).
struct IconDisc: View {
    let symbol: String
    var fill: Color = NirColor.wash
    var body: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .regular)).foregroundStyle(NirColor.dim2)
            .frame(width: 28, height: 36).accessibilityHidden(true)
    }
}

extension ListRow where Leading == IconDisc, Trailing == Chevron {
    init(icon: String, title: Text, subtitle: Text? = nil, unread: Bool = false) {
        self.init(title: title, subtitle: subtitle, unread: unread, leading: { IconDisc(symbol: icon) }, trailing: { Chevron() })
    }
}

extension ListRow where Leading == IconDisc {
    init(icon: String, title: Text, subtitle: Text? = nil, unread: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, subtitle: subtitle, unread: unread, leading: { IconDisc(symbol: icon) }, trailing: trailing)
    }
}

// MARK: - Chip tabs

/// A row of tabs that scrolls sideways when the words are long (Hindi). The selected tab is ink.
private struct ChipTabsWidth: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct ChipTabs<T: Hashable>: View {
    let options: [(T, LocalizedStringKey)]
    @Binding var selection: T
    @State private var contentWidth: CGFloat = 0
    @State private var viewWidth: CGFloat = 0

    @Environment(\.dynamicTypeSize) private var dtype

    private func chip(_ i: Int, wide: Bool) -> some View {
        let on = options[i].0 == selection
        return Button { if !on { Haptic.selection(); withAnimation(.smooth(duration: 0.2)) { selection = options[i].0 } } } label: {
            Text(options[i].1).font(.ui(14.5, .uiStrong, relativeTo: .subheadline)).lineLimit(wide ? 2 : 1).multilineTextAlignment(.center)
                .foregroundStyle(on ? NirColor.onAccent : NirColor.ink)
                .padding(.horizontal, 14).padding(.vertical, wide ? 8 : 0).frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
                .background(on ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(on ? NirColor.ink : NirColor.rule, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
        }
        .buttonStyle(.kitPress).id(i)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    var body: some View {
        // At accessibility text sizes the tabs stack as full-width buttons, so no word is cut and nothing hides behind a sideways scroll.
        if dtype.isAccessibilitySize {
            VStack(spacing: 8) { ForEach(options.indices, id: \.self) { chip($0, wide: true) } }
        } else { scrolling }
    }

    private var scrolling: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(options.indices, id: \.self) { chip($0, wide: false) }
                }
                .padding(.horizontal, KitLayout.gutter)
                .background(GeometryReader { g in Color.clear.preference(key: ChipTabsWidth.self, value: g.size.width) })
            }
            .padding(.horizontal, -KitLayout.gutter)
            .background(GeometryReader { g in Color.clear.onAppear { viewWidth = g.size.width }.onChange(of: g.size.width) { _, w in viewWidth = w } })
            .onPreferenceChange(ChipTabsWidth.self) { contentWidth = $0 }
            // When the chips are wider than the screen the last one fades out, which says "there is more, swipe".
            .mask(LinearGradient(stops: contentWidth > viewWidth + 1 ? [.init(color: .black, location: 0), .init(color: .black, location: 0.9), .init(color: .clear, location: 1)] : [.init(color: .black, location: 0), .init(color: .black, location: 1)], startPoint: .leading, endPoint: .trailing))
            .onChange(of: selection) { _, new in
                if let i = options.firstIndex(where: { $0.0 == new }) { withAnimation(.smooth(duration: 0.2)) { proxy.scrollTo(i, anchor: .center) } }
            }
        }
    }
}

// MARK: - Loading and error

/// Placeholder rows for a list that has not loaded. Static, never loops.
struct SkeletonList: View {
    var rows = 3
    var body: some View {
        NirCard {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(0..<rows, id: \.self) { _ in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(NirColor.wash).frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 8) { Skeleton(height: 14); Skeleton(width: 140, height: 11) }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// An empty list inside a card. No mascot.
struct EmptyCard<Action: View>: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey?
    @ViewBuilder var action: Action
    var body: some View { NirCard { EmptyState(title: title, message: message, symbol: nil) { action } } }
}

extension EmptyCard where Action == EmptyView {
    init(_ title: LocalizedStringKey, message: LocalizedStringKey? = nil) { self.init(title: title, message: message) { EmptyView() } }
}
