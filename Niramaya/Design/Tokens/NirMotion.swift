import SwiftUI

/// Nir · motion. The one place the motion system is defined.
///
/// Four durations, one family of curves. Every animation is critically damped
/// (`.smooth`, a spring with zero bounce): no bounce, no overshoot, so a figure
/// never passes its final value. Always name an animation from here rather than
/// reaching for `.spring`, `.bouncy` or `.snappy`.
///
///   instant  110 ms  presses and toggles
///   quick    160 ms  small reveals, chips, selection
///   standard 240 ms  the default: content arriving, a value changing
///   sheet    320 ms  sheets and large surfaces
///
/// REDUCED MOTION means fewer and gentler, not zero. Opacity and colour survive;
/// movement collapses to `reducedFloor`.
public enum NirMotion {

    // durations, in seconds

    public enum Duration {
        public static let instant: Double = 0.110
        public static let quick: Double = 0.160
        public static let standard: Double = 0.240
        public static let sheet: Double = 0.320
    }

    /// The loading skeleton's one slow pulse. Not a motion token: it only runs
    /// while something is loading.
    public static let skeleton: Double = 1.150

    /// The floor a movement duration collapses to under Reduce Motion. Not
    /// zero: a zero-length animation cancels SwiftUI's transition machinery.
    public static let reducedFloor: Double = 0.001

    // legacy names, mapped onto the four

    public static let press: Double = Duration.instant
    public static let hover: Double = 0.150

    // the website's authored moments (overview-motion.css)
    //
    // One-shot entrances. Each plays once, when the object first appears, and
    // never again on a tab switch or a refetch. Under Reduce Motion they are
    // replaced by their resting state (or a short opacity fade).

    public enum Moment {
        /// `rise-in` / `ov-rise`: opacity 0 to 1 and a 0.18em lift.
        public static let rise: Double = 0.250
        /// The stagger between siblings that rise (`--d * 70ms`).
        public static let riseStagger: Double = 0.040
        /// `ov-sweep`: a dial ring sweeping from empty to its value.
        public static let sweep: Double = 1.200
        /// `ov-draw`: a line drawing itself (sparkline, tether).
        public static let draw: Double = 1.100
        /// `ov-fill` / `bd-liquid`: a tile or treemap cell's liquid rising.
        public static let fill: Double = 0.800
        /// `ov-bar`: a chart bar growing from its baseline.
        public static let bar: Double = 0.700
        /// `ov-pop`: a disc or a marker scaling in from 0.6.
        public static let pop: Double = 0.250
        /// `ov-tick`: one bezel tick fading in (`--d * 18ms + 120ms`).
        public static let tick: Double = 0.250
    }

    /// An authored one-shot moment on the web's ease-out curve. Under Reduce
    /// Motion it collapses to a short fade-length so nothing moves.
    public static func moment(_ seconds: Double, delay: Double = 0, reduceMotion: Bool = false) -> Animation {
        reduceMotion
            ? .easeOut(duration: 0.18)
            : Animation.timingCurve(0.23, 1, 0.32, 1, duration: seconds).delay(delay)
    }

    // curves (kept for the few timing-curve call sites)

    public static let easeOut = UnitCurve.bezier(
        startControlPoint: .init(x: 0.23, y: 1), endControlPoint: .init(x: 0.32, y: 1)
    )

    /// What `duration` becomes for the current accessibility setting. `hover`
    /// is a colour fade and keeps its length.
    public static func duration(_ duration: Double, reduceMotion: Bool) -> Double {
        guard reduceMotion, duration != hover else { return duration }
        return reducedFloor
    }

    /// A critically damped animation of the given length.
    public static func smooth(_ seconds: Double, reduceMotion: Bool = false) -> Animation {
        .smooth(duration: duration(seconds, reduceMotion: reduceMotion), extraBounce: 0)
    }

    /// A timing-curve animation on one of the named curves.
    public static func animation(
        _ curve: UnitCurve, _ seconds: Double, reduceMotion: Bool = false
    ) -> Animation {
        .timingCurve(curve, duration: NirMotion.duration(seconds, reduceMotion: reduceMotion))
    }

    public static func instant(reduceMotion: Bool = false) -> Animation { smooth(Duration.instant, reduceMotion: reduceMotion) }
    public static func quick(reduceMotion: Bool = false) -> Animation { smooth(Duration.quick, reduceMotion: reduceMotion) }
    public static func standard(reduceMotion: Bool = false) -> Animation { smooth(Duration.standard, reduceMotion: reduceMotion) }

    /// Something entering, pressing or revealing.
    public static func enter(reduceMotion: Bool = false) -> Animation { quick(reduceMotion: reduceMotion) }
    /// Something already on screen moving to a new value (a bar, a count).
    public static func move(reduceMotion: Bool = false) -> Animation { standard(reduceMotion: reduceMotion) }
    /// A sheet arriving from the bottom edge.
    public static func sheet(reduceMotion: Bool = false) -> Animation { smooth(Duration.sheet, reduceMotion: reduceMotion) }
    /// A dialog arriving in the centre.
    public static func dialog(reduceMotion: Bool = false) -> Animation { smooth(Duration.sheet, reduceMotion: reduceMotion) }
}


public extension Animation {
    /// A spring that becomes a short fade under Reduce Motion, for the places that cannot read the environment.
    static func nirSpring(duration: Double, bounce: Double) -> Animation {
        UIAccessibility.isReduceMotionEnabled ? .easeOut(duration: 0.15) : .spring(duration: duration, bounce: bounce)
    }
}
