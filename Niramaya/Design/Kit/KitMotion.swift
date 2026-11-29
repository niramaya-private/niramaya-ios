import SwiftUI

// The kit's motion vocabulary, ported from the website's overview-motion.css.
//
// Every moment here is ONE-SHOT: it plays the first time the object appears and
// then rests. Nothing loops. Under Reduce Motion movement is dropped and only a
// short opacity change survives (or nothing, where opacity would not help).

// MARK: - Rise in

/// `rise-in`: opacity 0 to 1 and a small lift (0.18em, about 8pt at body size),
/// 520ms on the web's ease-out. `index` staggers siblings by 70ms.
struct RiseIn: ViewModifier {
    var index: Int = 0
    var delay: Double = 0
    var lift: CGFloat = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.kitMotionDisabled) private var disabled
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || disabled ? 1 : 0)
            .offset(y: shown || disabled || reduceMotion ? 0 : lift)
            .onAppear {
                guard !shown else { return }
                withAnimation(NirMotion.moment(
                    NirMotion.Moment.rise,
                    delay: delay + Double(index) * NirMotion.Moment.riseStagger,
                    reduceMotion: reduceMotion
                )) { shown = true }
            }
    }
}

extension View {
    /// The web's `rise-in`. Use on a poster figure, a signature object or the
    /// first sections of a screen; never on rows that refetch.
    func riseIn(index: Int = 0, delay: Double = 0, lift: CGFloat = 8) -> some View {
        modifier(RiseIn(index: index, delay: delay, lift: lift))
    }

}

// MARK: - Draw progress

/// A 0 to 1 progress that runs once when the view appears: rings sweep, bars
/// fill, lines draw. Under Reduce Motion it starts at 1.
struct DrawOnAppear: ViewModifier {
    @Binding var progress: CGFloat
    var duration: Double
    var delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.kitMotionDisabled) private var disabled

    func body(content: Content) -> some View {
        content.onAppear {
            guard progress < 1 else { return }
            if reduceMotion || disabled { progress = 1; return }
            withAnimation(NirMotion.moment(duration, delay: delay)) { progress = 1 }
        }
    }
}

extension View {
    /// Drives `progress` from 0 to 1 once, on appear.
    func drawOnAppear(_ progress: Binding<CGFloat>, duration: Double, delay: Double = 0) -> some View {
        modifier(DrawOnAppear(progress: progress, duration: duration, delay: delay))
    }
}

// MARK: - Motion off (screenshots, galleries, previews)

private struct KitMotionDisabledKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True shows every kit object at rest with no entrance. The gallery's
    /// "at rest" snapshots and the stress previews set it.
    var kitMotionDisabled: Bool {
        get { self[KitMotionDisabledKey.self] }
        set { self[KitMotionDisabledKey.self] = newValue }
    }
}

// MARK: - Press feedback

/// Pressable tiles and rows: scale 0.97 over 110ms on ease-out, no bounce.
/// Under Reduce Motion it dims instead of scaling.
struct KitPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .scaleEffect(pressed && !reduceMotion ? scale : 1)
            .opacity(pressed && reduceMotion ? 0.7 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: NirMotion.press), value: pressed)
    }
}

extension ButtonStyle where Self == KitPressStyle {
    /// Scale 0.97 on press, the web's pressable tile.
    static var kitPress: KitPressStyle { KitPressStyle() }
}

// MARK: - Haptics

extension View {
}

// MARK: - Swipe actions on a row

/// What a swipe does: a glyph and word revealed behind the row, and the thing that happens past the threshold.
struct SwipeAct {
    let icon: String
    let label: LocalizedStringKey
    var tint: Color = NirColor.accent
    let run: () -> Void
}

/// True while any row is being swiped and for a moment after. A row that is itself one big Button checks this so lifting the finger
/// at the end of a swipe does not also open the row.
@MainActor enum NirSwipe {
    static var until = Date.distantPast
    static var active: Bool { Date() < until }
}

/// Swipe a row right (leading) or left (trailing) to run its action. A row in a ScrollView, not a List, so this is a horizontal drag that
/// only starts when the finger moves more sideways than up; a light tick marks the threshold; Reduce Motion keeps the action and drops the slide.
/// Every swipe is also an accessibility action, so nothing is reachable only by swiping.
struct NirSwipeRow: ViewModifier {
    var leading: SwipeAct?
    var trailing: SwipeAct?
    @State private var dx: CGFloat = 0
    @State private var armed = false
    @State private var recent = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let threshold: CGFloat = 84

    func body(content: Content) -> some View {
        content
            .environment(\.nirSwiping, recent)
            .offset(x: reduce ? 0 : dx)
            .background(alignment: dx >= 0 ? .leading : .trailing) { reveal }
            .simultaneousGesture(DragGesture(minimumDistance: 18, coordinateSpace: .local)
                .onChanged { g in
                    guard abs(g.translation.width) > abs(g.translation.height) * 1.6 else { return }
                    let w = g.translation.width
                    guard (w > 0 && leading != nil) || (w < 0 && trailing != nil) else { return }
                    recent = true; NirSwipe.until = .distantFuture
                    dx = max(-140, min(140, w * 0.8))
                    let now = abs(dx) >= threshold * 0.8
                    if now != armed { armed = now; if now { Haptic.light() } }
                }
                .onEnded { g in
                    let fire = abs(dx) >= threshold * 0.8
                    let act = dx > 0 ? leading : trailing
                    withAnimation(reduce ? nil : .spring(duration: 0.3, bounce: 0.2)) { dx = 0 }
                    armed = false
                    NirSwipe.until = Date().addingTimeInterval(0.35)
                    Task { try? await Task.sleep(for: .milliseconds(350)); recent = false }
                    if fire { act?.run() }
                })
            .accessibilityAction(named: Text(leading?.label ?? "")) { leading?.run() }
            .accessibilityAction(named: Text(trailing?.label ?? "")) { trailing?.run() }
    }

    @ViewBuilder private var reveal: some View {
        let act = dx > 0 ? leading : trailing
        if let act, abs(dx) > 4 {
            Label { Text(act.label) } icon: { Image(systemName: act.icon) }
                .font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(act.tint).lineLimit(1)
                .padding(.horizontal, 14).opacity(min(1, Double(abs(dx)) / 60)).accessibilityHidden(true)
        }
    }
}

extension View {
    func nirSwipe(leading: SwipeAct? = nil, trailing: SwipeAct? = nil) -> some View {
        modifier(NirSwipeRow(leading: leading, trailing: trailing))
    }
}

// MARK: - Entrance and bump

/// A short, staggered fade-and-rise the first time a section appears. Skipped under Reduce Motion.
struct NirEntrance: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content
            .opacity(shown || reduce ? 1 : 0)
            .offset(y: shown || reduce ? 0 : 10)
            .onAppear {
                guard !shown else { return }
                var scale = 1.0
                #if DEBUG
                scale = Launch.value("-motionscale").flatMap(Double.init) ?? 1   // slows the entrance so a screenshot can catch it half way
                #endif
                withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.28 * scale).delay(Double(min(index, 6)) * 0.04 * scale)) { shown = true }
            }
    }
}

extension View {
    func nirEntrance(_ index: Int) -> some View { modifier(NirEntrance(index: index)) }

    /// A small pop whenever `value` changes (a count on a badge or a dot).
    func nirBump<V: Equatable>(_ value: V) -> some View {
        keyframeAnimator(initialValue: 1.0, trigger: value) { v, s in v.scaleEffect(s) } keyframes: { _ in
            KeyframeTrack { CubicKeyframe(1.35, duration: 0.12); SpringKeyframe(1.0, duration: 0.25, spring: .bouncy) }
        }
    }
}

private struct SwipingKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True while a row is being swiped (and for a moment after), so the row's own tap does not also fire.
    var nirSwiping: Bool { get { self[SwipingKey.self] } set { self[SwipingKey.self] = newValue } }
}
