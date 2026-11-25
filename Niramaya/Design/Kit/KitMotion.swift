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

    /// Staggered rows: the first `limit` rise in 40ms apart, the rest appear
    /// at once (a long list must not take seconds to settle).
    func staggered(_ index: Int, limit: Int = 8) -> some View {
        modifier(RiseIn(index: 0, delay: Double(min(index, limit)) * 0.04, lift: 6))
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

/// Haptics are for outcomes only: success, warning, error. Never on a scroll,
/// a tab change or a plain tap.
enum KitHaptic {
    case success, warning, error

    var feedback: SensoryFeedback {
        switch self {
        case .success: .success
        case .warning: .warning
        case .error: .error
        }
    }
}

extension View {
    /// Plays `haptic` each time `trigger` changes.
    func kitHaptic<T: Equatable>(_ haptic: KitHaptic, trigger: T) -> some View {
        sensoryFeedback(haptic.feedback, trigger: trigger)
    }
}
