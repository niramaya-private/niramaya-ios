import SwiftUI
import Observation

// MARK: Layout helpers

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

struct DashedOutline: ViewModifier {
    var color: Color
    var radius: CGFloat = Radius.pill
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(color, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
    }
}

/// Scrolling page on the paper background with the 20 pt margin.
struct ScreenScroll<Content: View>: View {
    var spacing: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, Space.margin).padding(.top, Space.s).padding(.bottom, Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.paper.ignoresSafeArea())
    }
}

// MARK: PageHeader

struct PageHeader: View {
    var eyebrow: LocalizedStringKey?
    var title: Text
    var subtitle: Text?
    var trailing: AnyView?
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let eyebrow { Text(eyebrow).font(.eyebrow).textCase(.uppercase).tracking(0.6).foregroundStyle(Color.muted) }
                title.font(.screenTitle).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if let subtitle { subtitle.font(.bodyUI).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            if let trailing { trailing }
        }
    }
}

extension PageHeader {
    init(eyebrow: LocalizedStringKey? = nil, _ title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil) {
        self.init(eyebrow: eyebrow, title: Text(title), subtitle: subtitle.map { Text($0) }, trailing: nil)
    }
    init(eyebrow: LocalizedStringKey? = nil, verbatimTitle: String, subtitle: String? = nil, trailing: AnyView? = nil) {
        self.init(eyebrow: eyebrow, title: Text(verbatim: verbatimTitle), subtitle: subtitle.map { Text(verbatim: $0) }, trailing: trailing)
    }
}

/// Small section label above a card.
struct SectionLabel: View {
    let key: LocalizedStringKey
    init(_ key: LocalizedStringKey) { self.key = key }
    var body: some View { Text(key).font(.sectionTitle).foregroundStyle(Color.muted).padding(.top, Space.xs).accessibilityAddTraits(.isHeader) }
}

// MARK: Card

struct Card<Content: View>: View {
    var title: LocalizedStringKey?
    var fill: Color = .surface
    var stroke: Color = .line
    var edge: Color?
    var padding: CGFloat = Space.l
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let title { Text(title).font(.sectionTitle).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(fill, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(edge ?? stroke, lineWidth: edge == nil ? 1 : 1.5))
    }
}

/// A card made of rows with hairline dividers, 56 pt minimum per row.
struct RowGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { _VariadicView.Tree(DividedLayout()) { content } }
            .frame(maxWidth: .infinity)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.line))
            .clipShape(RoundedRectangle(cornerRadius: Radius.card))
    }
}

private struct DividedLayout: _VariadicView_UnaryViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        VStack(spacing: 0) {
            ForEach(children) { child in
                child
                if child.id != last { Divider().overlay(Color.line).padding(.leading, Space.l) }
            }
        }
    }
}

/// Icon in a neem tinted circle, title, subtitle, trailing slot.
struct Row<Trailing: View>: View {
    var icon: String?
    var title: Text
    var subtitle: Text?
    var mono = false
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: Space.m) {
            if let icon {
                Image(systemName: icon).font(.system(size: 17, weight: .regular)).foregroundStyle(Color.accentText)
                    .frame(width: 40, height: 40).background(Color.neem50, in: Circle()).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                title.font(mono ? .data(17, .medium) : .rowTitle).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                if let subtitle { subtitle.font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: Space.s)
            trailing
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        .frame(minHeight: Space.rowMin)
        .contentShape(Rectangle())
    }
}

extension Row where Trailing == EmptyView {
    init(icon: String? = nil, title: Text, subtitle: Text? = nil, mono: Bool = false) {
        self.init(icon: icon, title: title, subtitle: subtitle, mono: mono) { EmptyView() }
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }
}

// MARK: Chips

struct Chip: View {
    var text: Text
    var icon: String?
    var fg: Color
    var bg: Color = .clear
    var dashed = false
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
            text.font(.ui(13, .medium, relativeTo: .footnote)).multilineTextAlignment(.leading)
        }
        .foregroundStyle(fg).padding(.horizontal, 10).padding(.vertical, 4)
        .background(bg, in: Capsule())
        .if(dashed) { $0.modifier(DashedOutline(color: fg.opacity(0.8))) }
        .if(!dashed && bg == .clear) { $0.overlay(Capsule().strokeBorder(fg.opacity(0.6))) }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Draft (dashed, pencil), Confirmed (solid, check), Unknown (dashed grey, dash). Words always present.
struct StateChip: View {
    let state: ChipState
    var text: LocalizedStringKey?
    init(_ state: ChipState, _ text: LocalizedStringKey? = nil) { self.state = state; self.text = text }
    init(raw: String?, _ text: LocalizedStringKey? = nil) { self.state = ChipState(raw); self.text = text }
    var body: some View {
        switch state {
        case .draft: Chip(text: Text(text ?? "state.draft"), icon: "pencil", fg: .check, bg: Color.checkBg.opacity(0.6), dashed: true)
        case .confirmed: Chip(text: Text(text ?? "state.confirmed"), icon: "checkmark", fg: .fine, bg: .fineBg)
        case .unknown: Chip(text: Text(text ?? "state.unknown"), icon: "minus.circle", fg: .unknown, bg: .clear, dashed: true)
        }
    }
}

struct SeverityChip: View {
    let severity: Severity
    var body: some View { Chip(text: Text(severity.labelKey), icon: severity.icon, fg: severity.color, bg: severity.bg, dashed: severity == .notChecked) }
}

/// Where a claim came from. Tap to open the record line.
struct SourceChip: View {
    let text: String
    var number: Int?
    var action: (() -> Void)?
    var body: some View {
        Button { Haptic.selection(); action?() } label: {
            HStack(spacing: 6) {
                Image(systemName: "doc.text").font(.system(size: 12))
                if let number { Text(verbatim: "[\(number)]").font(.data(13, .medium, relativeTo: .footnote)) }
                Text(verbatim: text).font(.ui(13, .medium, relativeTo: .footnote)).multilineTextAlignment(.leading)
            }
            .foregroundStyle(Color.accentText).padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.neem50, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.neem300.opacity(0.5)))
            .frame(minHeight: Space.target)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("source.label")).accessibilityValue(Text(verbatim: text))
    }
}

// MARK: Banners and notices

struct SeverityBanner<Trailing: View>: View {
    let severity: Severity
    var title: Text
    var message: Text?
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: severity.icon).font(.system(size: 20)).foregroundStyle(severity.color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(severity.labelKey).font(.eyebrow).textCase(.uppercase).foregroundStyle(severity.color)
                title.font(.rowTitle).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                if let message { message.font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(Space.l).frame(maxWidth: .infinity, alignment: .leading)
        .background(severity.bg, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(severity == .notChecked ? Color.unknown : severity.color.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: severity == .notChecked ? [4, 3] : [])))
        .accessibilityElement(children: .combine)
    }
}
extension SeverityBanner where Trailing == EmptyView {
    init(_ severity: Severity, title: Text, message: Text? = nil) { self.init(severity: severity, title: title, message: message) { EmptyView() } }
}

/// What happened, and that nothing was lost.
struct Notice: View {
    var severity: Severity = .info
    var text: Text
    var retry: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: severity.icon).foregroundStyle(severity.color).accessibilityHidden(true)
            text.font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let retry { Button("common.retry") { retry() }.font(.ui(15, .semibold, relativeTo: .subheadline)).foregroundStyle(Color.accentText).frame(minHeight: Space.target) }
        }
        .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
        .background(severity.bg, in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
    }
}
extension Notice {
    init(_ key: LocalizedStringKey, severity: Severity = .info) { self.init(severity: severity, text: Text(key)) }
    init(verbatim: String, severity: Severity = .info, retry: (() -> Void)? = nil) { self.init(severity: severity, text: Text(verbatim: verbatim), retry: retry) }
}

struct EmptyState: View {
    var icon: String = "tray"
    var title: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: Space.m) {
            Image(systemName: icon).font(.system(size: 28)).foregroundStyle(Color.muted).accessibilityHidden(true)
            Text(title).font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(SecondaryButtonStyle()) }
        }
        .frame(maxWidth: .infinity).padding(Space.xl)
    }
}

/// "Decision support only. Demo data."
struct DisclaimerBar: View {
    var extra: LocalizedStringKey?
    var body: some View {
        VStack(spacing: 4) {
            Text("app.disclaimer.short").font(.ui(13, .medium, relativeTo: .footnote))
            if let extra { Text(extra).font(.ui(13, relativeTo: .footnote)) }
        }
        .foregroundStyle(Color.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, Space.s)
        .accessibilityElement(children: .combine)
    }
}

struct DisclaimerFooter: View {
    var body: some View { DisclaimerBar(extra: "app.synthetic") }
}

// MARK: Buttons

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var tint: Color = .accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(17, .semibold)).foregroundStyle(Color.onAccent).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: Space.rowMin).padding(.horizontal, Space.l)
            .background(tint.opacity(enabled ? 1 : 0.35), in: RoundedRectangle(cornerRadius: Radius.card))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, p in if p { Haptic.light() } }
            .contentShape(Rectangle())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var tint: Color = .accentText
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(17, .semibold)).foregroundStyle(tint.opacity(enabled ? 1 : 0.5)).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: Space.rowMin).padding(.horizontal, Space.l)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(tint.opacity(enabled ? 1 : 0.4), lineWidth: 1.5))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

struct QuietButtonStyle: ButtonStyle {
    var tint: Color = .accentText
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(15, .semibold, relativeTo: .subheadline)).foregroundStyle(tint).frame(minHeight: Space.target).opacity(configuration.isPressed ? 0.6 : 1).contentShape(Rectangle())
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle { static var primary: PrimaryButtonStyle { PrimaryButtonStyle() } }
extension ButtonStyle where Self == SecondaryButtonStyle { static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() } }
extension ButtonStyle where Self == QuietButtonStyle { static var quiet: QuietButtonStyle { QuietButtonStyle() } }

// MARK: Sheet

/// Content of a bottom sheet: grab handle, title, close. Present with `.sheet`, the system supplies the rise and the shadow.
struct SheetScaffold<Content: View>: View {
    var title: LocalizedStringKey
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .center) {
                    Text(title).font(.display(26, relativeTo: .title2)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.ink).frame(width: Space.target, height: Space.target)
                            .background(Color.wash, in: Circle())
                    }.accessibilityLabel(Text("common.close"))
                }
                content
            }
            .padding(.horizontal, Space.margin).padding(.top, Space.xl).padding(.bottom, Space.xl)
        }
        .background(Color.paper.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.paper)
        .presentationCornerRadius(24)
    }
}

// MARK: Toast with Undo

@Observable @MainActor
final class ToastCenter {
    struct Toast: Identifiable { let id = UUID(); let text: String; let undoable: Bool }
    var current: Toast?
    private var commit: (() -> Void)?
    private var onUndo: (() -> Void)?
    private var task: Task<Void, Never>?

    /// A plain message that goes away by itself.
    func say(_ text: String) {
        flush()
        let t = Toast(text: text, undoable: false)
        current = t
        task = Task { try? await Task.sleep(for: .seconds(3)); if current?.id == t.id { current = nil } }
    }

    /// The action runs after 5 seconds unless the person taps Undo. Nothing is sent to the server before then.
    func deferred(_ text: String, undo: (() -> Void)? = nil, commit: @escaping () -> Void) {
        flush()
        let t = Toast(text: text, undoable: true)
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
                HStack(spacing: Space.m) {
                    Text(verbatim: t.text).font(.ui(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.paper).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if t.undoable {
                        Button("common.undo") { toasts.undo() }.font(.ui(15, .semibold, relativeTo: .subheadline)).foregroundStyle(Color.neem300).frame(minWidth: Space.target, minHeight: Space.target)
                    }
                }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s)
                .background(Color.ink, in: RoundedRectangle(cornerRadius: Radius.card))
                .padding(.horizontal, Space.margin)
                .transition(reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .onAppear { UIAccessibility.post(notification: .announcement, argument: t.text) }
            }
        }
        .animation(reduce ? Motion.quick : Motion.settle, value: toasts.current?.id)
    }
}

// MARK: Misc

/// Round progress ring used for the Health today rings. Dashed grey when there is no data.
struct MiniRing: View {
    var icon: String
    var progress: Double?
    var tint: Color = .accent
    var body: some View {
        ZStack {
            if let progress {
                Circle().stroke(Color.neem100, lineWidth: 5)
                Circle().trim(from: 0, to: min(max(progress, 0.02), 1)).stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            } else {
                Circle().stroke(Color.unknown.opacity(0.6), style: StrokeStyle(lineWidth: 3, dash: [3, 4]))
            }
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(progress == nil ? Color.unknown : Color.accentText)
        }
        .frame(width: 52, height: 52).accessibilityHidden(true)
    }
}

struct Initials: View {
    let name: String
    var size: CGFloat = 56
    var body: some View {
        let parts = name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
        Text(verbatim: parts.uppercased()).font(.display(size * 0.38, relativeTo: .title2)).foregroundStyle(Color.neem700)
            .frame(width: size, height: size).background(Color.neem100, in: Circle()).accessibilityHidden(true)
    }
}
