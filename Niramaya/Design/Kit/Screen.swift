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
    /// Debug only: `-scrolly 700` opens every page already scrolled, so a screenshot can show the lower part.
    @State private var position = ScrollPosition()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, KitLayout.gutter)
                .padding(.top, KitLayout.titleTop)
                .padding(.bottom, 120)
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerRelativeFrame(.horizontal)
        }
        .scrollPosition($position)
        .task { if let y = Launch.value("-scrolly").flatMap({ Double($0) }) { try? await Task.sleep(for: .milliseconds(1800)); position.scrollTo(y: y) } }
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
                    .foregroundStyle(NirColor.dim2)
                    .frame(width: 28, height: NirSpace.chip)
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
                Button { if !on { Haptic.selection(); withAnimation(.smooth(duration: 0.24)) { selection = options[i].0 } } } label: {
                    Text(options[i].1)
                        .font(.ui(13, .uiStrong, relativeTo: .body))
                        .foregroundStyle(on ? NirColor.onAccent : NirColor.dim2)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.control + 3, style: .continuous))
    }

    private func stacked(_ i: Int) -> some View {
        let on = options[i].0 == selection
        return Button { if !on { Haptic.selection(); selection = options[i].0 } } label: {
            Text(options[i].1).font(.ui(15, .uiStrong, relativeTo: .body)).multilineTextAlignment(.center)
                .foregroundStyle(on ? NirColor.onAccent : NirColor.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(on ? NirColor.ink : NirColor.line, lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Initials on a quiet disc with a hairline (a clinician or a person).
struct Initials: View {
    let name: String
    var size: CGFloat = 56
    var body: some View {
        let parts = name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
        Text(verbatim: parts.uppercased()).font(.display(size * 0.38, relativeTo: .title2)).foregroundStyle(NirColor.ink)
            .frame(width: size, height: size).background(NirColor.wash, in: Circle())
            .overlay(Circle().strokeBorder(NirColor.rule, lineWidth: NirStroke.hair)).accessibilityHidden(true)
    }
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

    /// A toast with Undo whose work is already running somewhere else (the dose store keeps one timer per dose).
    /// A new one replaces the one on screen, it never cancels the earlier work.
    func undoable(_ text: String, undo: @escaping () -> Void) {
        task?.cancel()
        let c = commit; commit = nil; c?()   // a waiting deferred action (not a dose) still runs
        let t = Entry(text: text, undoable: true)
        current = t; onUndo = undo
        task = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled, current?.id == t.id { current = nil; onUndo = nil } }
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
