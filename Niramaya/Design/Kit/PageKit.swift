import SwiftUI

// Phase 66: the page templates every internal page is built from, so no page is a bare grey list.
//   PageHeader     large title, one plain line, a pine icon tile, optional summary chips
//   SummaryHero    the headline number or state of the page, on deep pine, optionally with a ring
//   PageSection    a titled block, rows in one layered card, a staggered entrance
//   RichRow        icon tile, title, one secondary line, a state pill or chevron
//   StatusStepper  a status flow: Sent, Accepted, Seen
//   FriendlyEmpty  a drawn illustration, one line of why, one primary button

// MARK: - Wrap layout (chips that flow onto a second line instead of clipping)

struct WrapLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.init(width: w, height: nil))
            if x > 0, x + sz.width > w { x = 0; y += row + spacing; row = 0 }
            x += sz.width + spacing; row = max(row, sz.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(w, maxX), height: y + row)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.init(width: bounds.width, height: nil))
            if x > bounds.minX, x + sz.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: .init(sz)); x += sz.width + spacing; row = max(row, sz.height)
        }
    }
}

// MARK: - 1. PageHeader

/// A small quiet fact under the title: "3 recorded", "1 overdue".
struct PageChip: Identifiable { let id = UUID(); let text: String; var icon: String?; var tone: Tone = .quiet; enum Tone { case quiet, accent } }

struct PageHeader: View {
    let title: Text
    var subtitle: LocalizedStringKey?
    var icon: String
    var chips: [PageChip] = []
    @Environment(\.dynamicTypeSize) private var dtype

    init(_ title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil, icon: String, chips: [PageChip] = []) {
        self.title = Text(title); self.subtitle = subtitle; self.icon = icon; self.chips = chips
    }
    init(verbatim title: String, subtitle: LocalizedStringKey? = nil, icon: String, chips: [PageChip] = []) {
        self.title = Text(verbatim: title); self.subtitle = subtitle; self.icon = icon; self.chips = chips
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    title.font(.display(34, relativeTo: .largeTitle)).tracking(-0.5).foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if let subtitle, !dtype.isAccessibilitySize { Text(subtitle).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                IconTile(symbol: icon, size: 48)
            }
            if !chips.isEmpty {
                WrapLayout(spacing: 8) {
                    ForEach(chips) { c in
                        HStack(spacing: 5) {
                            if let i = c.icon { Image(systemName: i).font(.system(size: 11, weight: .semibold)).accessibilityHidden(true) }
                            Text(verbatim: c.text).font(.ui(13, .uiStrong, relativeTo: .footnote)).lineLimit(2)
                        }
                        .foregroundStyle(c.tone == .accent ? NirColor.accent : NirColor.dim2)
                        .padding(.horizontal, 10).frame(minHeight: 28)
                        .background(c.tone == .accent ? NirColor.mintSoft : NirColor.wash, in: Capsule())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .nirEntrance(0)
    }
}

/// The rounded icon tile in the pine tint.
struct IconTile: View {
    let symbol: String
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(NirColor.accent)
            .frame(width: size, height: size).background(NirColor.mintSoft, in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - 2. SummaryHero

/// The page's headline: a big figure or short phrase, a caption, optional ring and a quiet line underneath. Deep pine like Today's hero.
struct SummaryHero: View {
    var eyebrow: LocalizedStringKey?
    let headline: String
    var caption: String?
    var detail: String?
    /// 0...1 draws a ring on the left that fills smoothly.
    var progress: Double?
    var icon: String?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        NirHero {
            AdaptiveStack(spacing: 18) {
                if let progress {
                    NirRing(progress: progress, size: 84, lineWidth: 9, track: NirColor.stageWash, tint: NirColor.glow.opacity(0.6), lit: NirColor.glow) {
                        if let icon { Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(NirColor.stageInk) }
                    }
                } else if let icon {
                    Image(systemName: icon).font(.system(size: 22, weight: .semibold)).foregroundStyle(NirColor.glow)
                        .frame(width: 56, height: 56).background(NirColor.stageWash, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let eyebrow { Text(eyebrow).font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.6).textCase(.uppercase).foregroundStyle(NirColor.stageDim) }
                    Text(verbatim: headline).font(.display(28, relativeTo: .title)).tracking(-0.3).foregroundStyle(NirColor.stageInk)
                        .fixedSize(horizontal: false, vertical: true).contentTransition(.numericText())
                    if let caption { Text(verbatim: caption).font(.ui(15, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.stageDim).fixedSize(horizontal: false, vertical: true) }
                    if let detail { Text(verbatim: detail).font(.nir(.mono, size: 13, relativeTo: .footnote)).foregroundStyle(NirColor.stageDim).fixedSize(horizontal: false, vertical: true).padding(.top, 2) }
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
        .animation(.smooth(duration: 0.3), value: headline)
        .nirEntrance(1)
    }
}

// MARK: - 3. PageSection and RichRow

/// A titled block with its rows in one layered card (hairlines between rows) and a staggered entrance.
struct PageSection<Content: View>: View {
    var title: LocalizedStringKey?
    var caption: String?
    var index = 2
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            if let title { SectionHeader(title, caption: caption) }
            VStack(spacing: 0) { _VariadicView.Tree(PageDivided()) { content } }
                .padding(.horizontal, 14).frame(maxWidth: .infinity).nirLayered()
        }
        .nirEntrance(index)
    }
}

private struct PageDivided: _VariadicView_UnaryViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        VStack(spacing: 0) { ForEach(children) { c in c; if c.id != last { KitHairline() } } }
    }
}

/// The one rich row: an icon tile, a title, one secondary line, then a state pill, a custom trailing view or a chevron.
struct RichRow<Trailing: View>: View {
    var icon: String
    let title: Text
    var subtitle: Text?
    var chevron = false
    /// A wide pill (a status word) goes under the text instead of squeezing the title.
    var trailingBelow = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: icon, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                title.font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if let subtitle { subtitle.font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(3).fixedSize(horizontal: false, vertical: true) }
                if trailingBelow { trailing.padding(.top, 4) }
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            if !trailingBelow { trailing }
            if chevron { Chevron() }
        }
        .padding(.vertical, 10).frame(minHeight: 60).contentShape(Rectangle())
    }
}

extension RichRow where Trailing == EmptyView {
    init(icon: String, title: Text, subtitle: Text? = nil, chevron: Bool = true) {
        self.init(icon: icon, title: title, subtitle: subtitle, chevron: chevron, trailingBelow: false) { EmptyView() }
    }
}

// MARK: - 4. StatusStepper

struct StepperStep: Identifiable {
    enum State { case done, current, todo, stopped }
    let id = UUID(); let label: String; var state: State
}

/// A status flow as dots on a line: filled and checked when done, a ring when current, dashed when not yet, a dash when stopped (declined, cancelled).
/// At large text sizes it becomes a vertical list so no word is cut.
struct StatusStepper: View {
    let steps: [StepperStep]
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Group {
            if size.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) { ForEach(steps) { s in HStack(spacing: 10) { dot(s); label(s) } } }
            } else {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { n, s in
                        VStack(spacing: 6) {
                            HStack(spacing: 0) {
                                Rectangle().fill(n == 0 ? Color.clear : line(steps[n - 1], s)).frame(height: 2)
                                dot(s)
                                Rectangle().fill(n == steps.count - 1 ? Color.clear : line(s, steps[n + 1])).frame(height: 2)
                            }
                            label(s).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: steps.map { "\($0.label), \(word($0.state))" }.joined(separator: ". ")))
    }

    private func word(_ s: StepperStep.State) -> String {
        switch s { case .done: L.t("stepper.done"); case .current: L.t("stepper.current"); case .todo: L.t("stepper.todo"); case .stopped: L.t("stepper.stopped") }
    }
    private func line(_ a: StepperStep, _ b: StepperStep) -> Color { a.state == .done && (b.state == .done || b.state == .current) ? NirColor.accent : NirColor.line }
    private func label(_ s: StepperStep) -> some View {
        Text(verbatim: s.label).font(.ui(12.5, s.state == .current ? .uiStrong : .ui, relativeTo: .caption))
            .foregroundStyle(s.state == .todo ? NirColor.dim : NirColor.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private func dot(_ s: StepperStep) -> some View {
        ZStack {
            switch s.state {
            case .done:
                Circle().fill(NirColor.accent).frame(width: 22, height: 22)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(NirColor.onAccent)
            case .current:
                Circle().strokeBorder(NirColor.accent, lineWidth: 2.5).frame(width: 22, height: 22)
                Circle().fill(NirColor.accent).frame(width: 8, height: 8)
            case .todo: Circle().strokeBorder(NirColor.line, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 22, height: 22)
            case .stopped:
                Circle().strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 22, height: 22)
                Image(systemName: "minus").font(.system(size: 10, weight: .heavy)).foregroundStyle(NirColor.dim)
            }
        }
        .animation(.nirSpring(duration: 0.35, bounce: 0.3), value: s.state == .done)
    }
}

// MARK: - 5. FriendlyEmpty

/// An empty page: a small drawn picture in the brand colours, why it is empty, and one primary button.
struct FriendlyEmpty: View {
    let symbol: String
    let title: LocalizedStringKey
    var reason: LocalizedStringKey?
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var float = false

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(NirColor.mintSoft).frame(width: 112, height: 112)
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(NirColor.saffronSoft).frame(width: 40, height: 40).rotationEffect(.degrees(14)).offset(x: 42, y: -34)
                Circle().strokeBorder(NirColor.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4])).frame(width: 136, height: 136)
                Image(systemName: symbol).font(.system(size: 38, weight: .semibold)).foregroundStyle(NirColor.accent)
            }
            .offset(y: float ? -3 : 3).accessibilityHidden(true)
            Text(title).font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let reason { Text(reason).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            if let actionTitle, let action {
                Button { Haptic.selection(); action() } label: { Text(actionTitle).frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true)).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 24).padding(.horizontal, 8)
        .onAppear { if !reduce { withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { float = true } } }
    }
}

// MARK: - Page helpers

extension View {
    /// A sticky primary button above the home indicator (Save, Done).
    func pageStickyAction(_ title: LocalizedStringKey, enabled: Bool = true, busy: Bool = false, id: String = "page-primary", _ action: @escaping () -> Void) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            Button { Haptic.light(); action() } label: {
                HStack(spacing: 8) { if busy { ProgressView().tint(NirColor.onAccent) }; Text(title) }.frame(maxWidth: .infinity)
            }
            .buttonStyle(.kit(.primary, fullWidth: true)).disabled(!enabled || busy).accessibilityIdentifier(id)
            .padding(.horizontal, KitLayout.gutter).padding(.top, 10).padding(.bottom, 8)
            .background(.regularMaterial)
        }
    }
}
