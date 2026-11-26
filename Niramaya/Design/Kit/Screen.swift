import SwiftUI
import UIKit
import Observation

// MARK: - Haptics. One vocabulary.

enum Haptic {
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func rigid() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred() }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Page scaffolds

/// A tab or detail page: cream canvas, 16pt gutter, panels 12pt apart, the page title block at
/// the top. The navigation bar title is inline and empty on tab pages, as on the reference.
struct ScreenScroll<Content: View>: View {
    var spacing: CGFloat = KitLayout.stackGap
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, KitLayout.gutter)
                .padding(.top, KitLayout.titleTop)
                .padding(.bottom, 120)
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerRelativeFrame(.horizontal)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(NirColor.background.ignoresSafeArea())
    }
}

/// Stacks horizontally, or vertically at accessibility text sizes so buttons never squeeze.
struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    var spacing: CGFloat = 12
    var alignment: VerticalAlignment = .center
    @ViewBuilder var content: Content
    var body: some View {
        if size.isAccessibilitySize { VStack(alignment: .leading, spacing: spacing) { content } }
        else { HStack(alignment: alignment, spacing: spacing) { content } }
    }
}

// MARK: - Panels and rows

/// A panel made of rows with hairline dividers.
struct RowGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { _VariadicView.Tree(DividedLayout()) { content } }
            .padding(.horizontal, KitLayout.panelPadding - 2)
            .frame(maxWidth: .infinity)
            .nativeCard()
    }
}

private struct DividedLayout: _VariadicView_UnaryViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        VStack(spacing: 0) {
            ForEach(children) { child in
                child
                if child.id != last { KitHairline() }
            }
        }
    }
}

/// A list row: an optional icon in a hairline circle, a 16 medium name, a 13 sub line, a trailing slot.
struct Row<Trailing: View>: View {
    var icon: String?
    var title: Text
    var subtitle: Text?
    var mono = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        AdaptiveRow(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(NirColor.ink)
                    .frame(width: NirSpace.chip, height: NirSpace.chip)
                    .overlay(Circle().strokeBorder(NirColor.ink, lineWidth: NirStroke.panel))
                    .accessibilityHidden(true)
            }
        } detail: {
            VStack(alignment: .leading, spacing: 2) {
                title.font(mono ? .figure(16, relativeTo: .callout) : .ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    subtitle.font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                }
            }
        } trail: {
            trailing
        }
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

extension Row where Trailing == EmptyView {
    init(icon: String? = nil, title: Text, subtitle: Text? = nil, mono: Bool = false) {
        self.init(icon: icon, title: title, subtitle: subtitle, mono: mono) { EmptyView() }
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(NirColor.dim).accessibilityHidden(true)
    }
}


/// A panel with an optional title in the panel-title rung. The default container.
struct Card<Content: View>: View {
    var title: LocalizedStringKey?
    var padding: CGFloat = KitLayout.panelPadding
    @ViewBuilder var content: Content

    var body: some View {
        KitPanel(padding: padding) {
            VStack(alignment: .leading, spacing: 12) {
                if let title { KitPanelTitle(title) }
                content
            }
        }
    }
}

/// Two to four options in a sliding ink capsule. The label is for VoiceOver.
struct Segments<T: Hashable>: View {
    let options: [(T, LocalizedStringKey)]
    @Binding var selection: T
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Group {
            if size.isAccessibilitySize {
                VStack(spacing: 6) { ForEach(options.indices, id: \.self) { stacked($0) } }
            } else {
                slider
            }
        }
    }

    private var slider: some View {
        let index = options.firstIndex { $0.0 == selection } ?? 0
        return HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { i in
                let on = i == index
                Button { if !on { Haptic.selection(); withAnimation(.smooth(duration: 0.34)) { selection = options[i].0 } } } label: {
                    Text(options[i].1)
                        .font(.ui(13, .uiStrong, relativeTo: .body))
                        .foregroundStyle(on ? NirColor.background : NirColor.dim2)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? NirColor.ink : Color.clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(NirColor.wash, in: Capsule())
    }

    private func stacked(_ i: Int) -> some View {
        let on = options[i].0 == selection
        return Button { if !on { Haptic.selection(); selection = options[i].0 } } label: {
            Text(options[i].1).font(.ui(15, .uiStrong, relativeTo: .body)).multilineTextAlignment(.center)
                .foregroundStyle(on ? NirColor.background : NirColor.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? NirColor.ink : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? NirColor.ink : NirColor.line, lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A coloured tile: a field of one fill, a display title, a mono figure, and a dark fill rising
/// with `progress` (the way a gauge fills). No progress draws no fill. A tile never sizes to its text.
struct FieldTile: View {
    let fill: Color
    let title: LocalizedStringKey
    let figure: String?
    let caption: LocalizedStringKey?
    var progress: Double?
    var symbol: String

    @State private var rise: CGFloat = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            fill
            if let progress {
                GeometryReader { g in
                    Rectangle()
                        .fill(Color.black.opacity(0.15))
                        .frame(height: g.size.height * min(max(progress, 0), 1) * rise)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 14, weight: .bold))
                    Text(title).font(.ui(13.5, .uiStrong, relativeTo: .footnote)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 14)
                if let figure {
                    Text(verbatim: figure)
                        .font(.figure(24, relativeTo: .title2)).tracking(-0.5)
                        .lineLimit(1).minimumScaleFactor(0.6)
                } else {
                    Text(verbatim: "\u{2013}").font(.figure(24, relativeTo: .title2))
                }
                if let caption {
                    Text(caption).font(.ui(12.5, relativeTo: .caption)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(NirColor.onField)
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minHeight: 132)
        .clipShape(RoundedRectangle(cornerRadius: NirRadius.card, style: .continuous))
        .environment(\.colorScheme, .light)
        .drawOnAppear($rise, duration: NirMotion.Moment.fill, delay: 0.3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(verbatim: figure ?? L.t("health.nodata_short")))
    }
}

/// Initials in a hairline circle (a clinician or a person).
struct Initials: View {
    let name: String
    var size: CGFloat = 56
    var body: some View {
        let parts = name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
        Text(verbatim: parts.uppercased()).font(.display(size * 0.38, relativeTo: .title2)).foregroundStyle(NirColor.ink)
            .frame(width: size, height: size).background(NirColor.pink, in: Circle())
            .overlay(Circle().strokeBorder(NirColor.ink, lineWidth: NirStroke.panel)).accessibilityHidden(true)
    }
}

/// "Decision support only. Synthetic data only." in the data caption, so it is on screen everywhere.
struct DisclaimerBar: View {
    var extra: LocalizedStringKey?
    var body: some View {
        VStack(spacing: 4) {
            Text("app.disclaimer.short").nirType(NirType.dataCaption)
            if let extra { Text(extra).nirType(NirType.dataCaption) }
        }
        .foregroundStyle(NirColor.dim).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, NirSpace.x8)
        .accessibilityElement(children: .combine)
    }
}

struct DisclaimerFooter: View {
    var body: some View { DisclaimerBar(extra: "app.synthetic") }
}

extension View {
    /// Applies a conditional modifier without changing identity of the rest of the chain.
    @ViewBuilder func `if`<T: View>(_ cond: Bool, _ f: (Self) -> T) -> some View { if cond { f(self) } else { self } }
}

// MARK: - Toast with Undo

@Observable @MainActor
final class ToastCenter {
    struct Entry: Identifiable { let id = UUID(); let text: String; let undoable: Bool }
    var current: Entry?
    private var commit: (() -> Void)?
    private var onUndo: (() -> Void)?
    private var task: Task<Void, Never>?

    /// A plain message that goes away by itself.
    func say(_ text: String) {
        flush()
        let t = Entry(text: text, undoable: false)
        current = t
        task = Task { try? await Task.sleep(for: .seconds(3)); if current?.id == t.id { current = nil } }
    }

    /// The action runs after 5 seconds unless the person taps Undo. Nothing is sent to the server before then.
    func deferred(_ text: String, undo: (() -> Void)? = nil, commit: @escaping () -> Void) {
        flush()
        let t = Entry(text: text, undoable: true)
        current = t; self.commit = commit; onUndo = undo
        task = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { flush() } }
    }

    func undo() {
        task?.cancel(); commit = nil; current = nil
        let u = onUndo; onUndo = nil
        Haptic.light(); u?()
    }

    /// Run any waiting action now (a new toast arrived, or the app is going to the background).
    func flush() {
        task?.cancel()
        let c = commit; commit = nil; onUndo = nil; current = nil
        c?()
    }
}

struct ToastHost: View {
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        ZStack {
            if let t = toasts.current {
                Toast(message: t.text, actionTitle: t.undoable ? "common.undo" : nil, action: t.undoable ? { toasts.undo() } : nil)
                    .padding(.horizontal, KitLayout.gutter)
                    .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: 8)))
                    .onAppear { UIAccessibility.post(notification: .announcement, argument: t.text) }
            }
        }
        .animation(NirMotion.enter(reduceMotion: reduce), value: toasts.current?.id)
    }
}
