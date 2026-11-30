import CoreGraphics
import Foundation

// The assistant mascot behaviour engine: springs, blinks, gaze, expressions, the syllable
// envelope, quirks, pokes and all geometry. Pure (no SwiftUI): `NirMascotView` only draws a
// `NirMascotFrame`. Colours come from the app's design tokens (`NirMascotLook`).
// Shape: a soft superellipse body (n = 2.8 x 0.93) with a ring that orbits it.

// MARK: - States and expressions

/// What the mascot is doing. `longTask` and `needsYou` have no assistant phase today; they are drawn by
/// the engine (and the DEBUG preview) so a future signal can switch them on.
enum NirMascotState: Equatable, CaseIterable {
    /// Nothing needs you: floats, looks around, blinks; falls asleep after 14 s.
    case idle
    /// You're talking: ears pop out, round eyes and raised brows, leans in, nods in your pauses.
    case listening
    /// Working: the ring spins with a moving gap, eyes up and aside.
    case thinking
    /// Longer work: a second, mirrored ring spins the other way, in the other direction.
    case longTask
    /// Answering: eyes bob and the ring ripples with each syllable.
    case speaking
    /// Needs your attention: every 3.4 s a ping (hop, blue ring flash and ripple), then it looks at
    /// you and up at a blue notification bubble above its shoulder.
    case needsYou
    /// Something went wrong: confused eyes and a question mark.
    case error
}

/// Every eye shape the prototype draws. Automatic expression picks among them per state.
enum NirMascotExpression: Equatable, CaseIterable {
    case neutral, attentive, happy, laughing, excited, surprised, curious, proud, shy
    case suspicious, unimpressed, confused, sad, scared, wink, sleepy, angry
    /// Swirling eyes after the blast. Never picked by hand (`pickable`).
    case dizzy

    /// The faces offered in the preview (the showcase's 17).
    static var pickable: [NirMascotExpression] { allCases.filter { $0 != .dizzy } }

    /// Rosy cheeks under the eyes.
    var blushes: Bool { [.shy, .happy, .laughing, .proud].contains(self) }
}

/// One frame of input: the state, the level that drives it (your mic while listening, the
/// assistant's output while speaking; ignored otherwise) and whether the session is connecting.
struct NirMascotInput: Equatable {
    var state: NirMascotState = .idle
    var level: Double = 0
    /// Connecting reads as idle with the eyes fading in.
    var connecting = false
    /// The mic is muted: the mascot naps (unless it is busy thinking or answering) and wakes when unmuted.
    var muted = false
    /// You are typing in the text box: the mascot looks down at it, watching.
    var typing = false
    /// The microphone couldn't start (permission, another app, a call): a small "mic off" badge.
    var micUnavailable = false

    /// The assistant's `AskPhase` mapped onto the mascot: listening follows your mic, speaking follows the voice.
    static func from(_ phase: AskPhase, level: Double, muted: Bool = false, typing: Bool = false, micUnavailable: Bool = false) -> NirMascotInput {
        var input: NirMascotInput
        switch phase {
        case .idle: input = NirMascotInput(state: .idle)
        case .listening: input = NirMascotInput(state: .listening, level: muted ? 0 : level)
        case .thinking: input = NirMascotInput(state: .thinking)
        case .speaking: input = NirMascotInput(state: .speaking, level: level)
        case .error: input = NirMascotInput(state: .error)
        }
        input.muted = muted
        input.typing = typing
        input.micUnavailable = micUnavailable
        return input
    }
}

// MARK: - Randomness

/// SplitMix64: small, fast and seedable, so tests can pin every random choice.
struct NirMascotRandom {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// Uniform in [0, 1).
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }

    /// Uniform in [a, b), the prototype's `rnd(a, b)`.
    mutating func range(_ a: Double, _ b: Double) -> Double { a + next() * (b - a) }

    /// True with probability `p`, the prototype's `Math.random() < p`.
    mutating func chance(_ p: Double) -> Bool { next() < p }
}

// MARK: - Springs

/// The prototype's damped spring: `vel += (k (t - v) - d vel) dt; v += vel dt`.
struct NirSpring: Equatable {
    var value: Double
    var target: Double
    var velocity = 0.0
    let stiffness: Double
    let damping: Double

    init(_ value: Double = 0, stiffness: Double = 140, damping: Double = 15) {
        self.value = value
        target = value
        self.stiffness = stiffness
        self.damping = damping
    }

    @discardableResult
    mutating func step(_ dt: Double) -> Double {
        velocity += (stiffness * (target - value) - damping * velocity) * dt
        value += velocity * dt
        return value
    }

    mutating func kick(_ amount: Double) { velocity += amount }

    /// Jump to the target and stop (reduce motion).
    mutating func settle() { value = target; velocity = 0 }
}

// MARK: - Blinks

/// Natural blinks: one every 2 to 5.5 s, 0.15 s long, 22 % of them doubled after a 0.06 s pause.
struct NirBlinkScheduler: Equatable {
    static let duration = 0.15
    static let doubleChance = 0.22
    static let doublePause = 0.06
    static let interval = 2.0...5.5

    /// Lid closure 0 (open) to 1 (shut).
    private(set) var value = 0.0
    private(set) var start = -1.0
    private(set) var nextBlink = 2.0
    private(set) var isDouble = false

    @discardableResult
    mutating func step(t: Double, rng: inout NirMascotRandom) -> Double {
        if start < 0, t > nextBlink {
            start = t
            isDouble = rng.chance(Self.doubleChance)
        }
        if start >= 0 {
            let p = (t - start) / Self.duration
            value = p < 1 ? max(0, sin(p * .pi)) : 0
            if p >= 1 {
                if isDouble {
                    isDouble = false
                    start = t + Self.doublePause
                } else {
                    start = -1
                    nextBlink = t + rng.range(Self.interval.lowerBound, Self.interval.upperBound)
                }
            }
        }
        return value
    }

    /// Starts a blink at `t` unless one is already running (an expression change blinks).
    mutating func trigger(at t: Double, double: Bool = false) {
        guard start < 0 else { return }
        start = t
        isDouble = double
    }
}

// MARK: - Syllables

/// Turns the assistant's real output level into the prototype's syllable envelope: a fast attack,
/// a softer release, and a hop whenever a stressed syllable peaks.
struct NirSyllableEnvelope: Equatable {
    static let attack = 0.03
    static let release = 0.11
    /// A peak above this, after the envelope fell below `rearm`, is a stressed syllable.
    static let hopThreshold = 0.82
    static let rearm = 0.55
    static let minHopGap = 0.2

    private(set) var value = 0.0
    private var armed = true
    private var lastHop = -10.0

    /// Returns true when this sample is a stressed syllable (hop).
    mutating func step(level: Double, t: Double, dt: Double) -> Bool {
        // Real levels sit around 0.3 to 0.85 while talking; stretch them onto 0...1.
        let target = min(max((level - 0.05) / 0.8, 0), 1)
        let tau = target > value ? Self.attack : Self.release
        value += (target - value) * (1 - exp(-dt / tau))
        if value < Self.rearm { armed = true }
        if armed, value > Self.hopThreshold, t - lastHop > Self.minHopGap {
            armed = false
            lastHop = t
            return true
        }
        return false
    }

    mutating func reset() { value = 0; armed = true }
}

/// The prototype's random syllables (90 to 190 ms, 18 % pauses), as a level for previews.
struct NirSyntheticVoice {
    private var rng: NirMascotRandom
    private var start = -10.0
    private var length = 0.0
    private var amp = 0.0

    init(seed: UInt64 = 7) { rng = NirMascotRandom(seed: seed) }

    mutating func level(at t: Double) -> Double {
        if t - start > length {
            start = t
            let gap = rng.chance(0.18)
            length = gap ? rng.range(0.12, 0.3) : rng.range(0.09, 0.19)
            amp = gap ? 0 : rng.range(0.3, 1)
        }
        let env = amp * sin(min(1, (t - start) / length) * .pi)
        return 0.05 + env * 0.8
    }

    /// The prototype's stand-in mic while listening without a microphone.
    static func mic(at t: Double) -> Double { 0.3 + 0.35 * abs(sin(t * 5.2) * sin(t * 2.3)) }
}

/// The showcase's stand-in for you talking: phrases of 1.2 to 2.6 s with pauses of 0.45 to 0.9 s,
/// so the preview shows the "mm-hmm" nods and the lean switching sides.
struct NirSyntheticListener {
    private var rng: NirMascotRandom
    private var talking = true
    private var until = -1.0

    init(seed: UInt64 = 11) { rng = NirMascotRandom(seed: seed) }

    mutating func level(at t: Double) -> Double {
        if until < 0 { until = t + rng.range(1.2, 2.6) }
        if t > until {
            talking.toggle()
            until = t + (talking ? rng.range(1.2, 2.6) : rng.range(0.45, 0.9))
        }
        return talking ? 0.35 + 0.5 * abs(sin(t * 9.1) * sin(t * 3.7)) : 0.04
    }
}

// MARK: - Quirks

/// Little things the mascot does on its own while nothing is asked of it, so it feels alive
/// rather than parked: each one eases in and out through the same springs as a state change.
enum NirMascotQuirk: CaseIterable, Equatable {
    /// Looks off to one side, then a quick double-take back at you.
    case glance
    /// Head tilt, eyes up and aside, curious face.
    case curious
    /// A happy squint with a tiny hop.
    case happy
    /// A small bounce.
    case hop
    /// Shows off: the ring whirls for a moment.
    case spin
    /// A yawn and a stretch: eyes squeeze, the body grows tall.
    case stretch
    /// A wink.
    case wink
    /// Looks straight at you with a slow blink.
    case gaze

    var length: Double {
        switch self {
        case .glance: 1.2
        case .curious: 1.9
        case .happy: 1.4
        case .hop: 0.7
        case .spin: 1.5
        case .stretch: 1.7
        case .wink: 0.8
        case .gaze: 1.8
        }
    }

    /// The face it pulls (nil keeps the automatic one).
    var expression: NirMascotExpression? {
        switch self {
        case .curious: .curious
        case .happy: .happy
        case .spin: .excited
        case .stretch: .sleepy
        case .wink: .wink
        case .gaze: .attentive
        case .glance, .hop: nil
        }
    }

    /// Quirks quiet enough for while you are talking but silent.
    var subtle: Bool { self == .glance || self == .curious || self == .gaze }

    /// How often each is picked (they should not all be equally common).
    var weight: Double {
        switch self {
        case .glance: 3
        case .curious: 2
        case .gaze: 2
        case .happy: 1.5
        case .hop: 1.5
        case .spin: 1
        case .stretch: 0.8
        case .wink: 0.7
        }
    }

    static func pick(subtleOnly: Bool, rng: inout NirMascotRandom) -> NirMascotQuirk {
        let pool = allCases.filter { !subtleOnly || $0.subtle }
        var r = rng.range(0, pool.map(\.weight).reduce(0, +))
        for q in pool { r -= q.weight; if r < 0 { return q } }
        return pool[pool.count - 1]
    }
}

// MARK: - Pokes

/// Quick pokes (each within 1.4 s of the last) count as a run, and the run escalates: the showcase's
/// `poke()` and `autoFace()`. 1 to 5 giggle and hop (the ears pop at the 3rd and shake from the
/// 4th); 6 to 10 laugh with an open mouth; 11 to 20 make it angry until 3.5 s after the last poke;
/// the 21st blasts it (burned to charcoal, dazed, then it shakes the soot off). Pure, for tests.
struct NirPokeRun: Equatable {
    static let window = 1.4
    static let blastAfter = 20
    static let angryFor = 3.5
    /// Each poke giggles (or laughs) this long.
    static let giggleFor = 1.2
    /// Pokes are ignored, and habits held, this long after a blast.
    static let blastLockout = 6.5
    /// The blast is drawn (smoke, ash) until this long after it.
    static let blastDrawn = 7.5

    enum Stage: Equatable { case giggle, laughing, angry, blast }

    enum Outcome: Equatable {
        /// Mid-blast: nothing happens.
        case ignored
        /// The n-th quick poke of a run (1...20).
        case poke(Int)
        /// The 21st: boom.
        case blast
    }

    private(set) var count = 0
    private(set) var lastPoke = -9.0
    private(set) var blastT: Double?

    static func stage(for count: Int) -> Stage {
        switch count {
        case ...5: .giggle
        case 6...10: .laughing
        case 11...blastAfter: .angry
        default: .blast
        }
    }

    @discardableResult
    mutating func poke(at t: Double) -> Outcome {
        if let b = blastT, t - b < Self.blastLockout { return .ignored }
        count = t - lastPoke < Self.window ? count + 1 : 1
        lastPoke = t
        if count > Self.blastAfter {
            blastT = t
            count = 0
            lastPoke = -9
            return .blast
        }
        return .poke(count)
    }

    /// Seconds since the blast while it is still playing out (nil otherwise).
    func blastElapsed(at t: Double) -> Double? {
        guard let b = blastT, t - b <= Self.blastDrawn, t >= b else { return nil }
        return t - b
    }

    /// Mid-blast: pokes ignored, habits held.
    func blasting(at t: Double) -> Bool { blastT.map { t - $0 < Self.blastLockout && t >= $0 } ?? false }

    /// Angry: 11 or more quick pokes, until 3.5 s after the last one.
    func angry(at t: Double) -> Bool { count > 10 && t - lastPoke < Self.angryFor }

    /// The face the pokes force, if any: the blast's angry / surprised / dizzy, angry, or the giggle.
    func face(at t: Double) -> NirMascotExpression? {
        if let bt = blastElapsed(at: t) {
            if bt < NirBlast.burst { return .angry }
            if bt < 2.4 { return .surprised }
            if bt < 5.6 { return .dizzy }
        }
        if angry(at: t) { return .angry }
        if t - lastPoke < Self.giggleFor { return count > 5 ? .laughing : .happy }
        return nil
    }

    /// Ears: half out at the 3rd quick poke, fully out from the 4th, for 1.7 s after the last one.
    func earsOut(at t: Double) -> Double {
        guard t - lastPoke < 1.7 else { return 0 }
        return count >= 4 ? 1 : count == 3 ? 0.55 : 0
    }

    /// How hard the ears shake (degrees), fading over 1.7 s, and how fast (Hz).
    func earShake(at t: Double) -> (amplitude: Double, hz: Double) {
        let since = t - lastPoke
        let hz = count >= 4 ? 7.5 : 5
        guard since < 1.7 else { return (0, hz) }
        return ((count >= 4 ? 30 : count == 3 ? 11 : 0) * max(0, 1 - since / 1.7), hz)
    }

    mutating func reset() { self = NirPokeRun() }
}

/// The blast's timeline, the showcase's `blastShake`, `charSVG` and the `swell`/`shakeOff` maths.
/// `bt` is seconds since the 21st poke.
enum NirBlast {
    /// Heat glow and tremble until the burst.
    static let burst = 0.55

    /// Swells 4 % while heating, then snaps back.
    static func swell(_ bt: Double) -> Double { bt < burst ? bt / burst : max(0, 1 - (bt - burst) * 6) }

    /// The charcoal fades in at the burst and holds until 5.2 s.
    static func charTarget(_ bt: Double) -> (target: Double, tau: Double) {
        (bt > 0.5 && bt < 5.2 ? 1 : 0, bt < 5.2 ? 0.05 : 0.9)
    }

    /// Shaking the soot off (5.1 to 5.9 s).
    static func shakeOff(_ bt: Double) -> Double { bt > 5.1 && bt < 5.9 ? sin((bt - 5.1) / 0.8 * .pi) : 0 }

    /// Embers along the edges, cooling over 2.2 s after the burst.
    static func ember(_ bt: Double) -> Double { max(0, 1 - max(0, bt - 0.6) / 2.2) }

    /// Screen shake in body radii: a tremble while heating, a hard shake for 0.55 s after the burst.
    /// (The showcase shook 2 px and 9 px with R about 152 px.)
    static func shake(_ bt: Double, t: Double) -> (x: Double, y: Double) {
        if bt < burst { let k = bt / burst; return (sin(t * 70) * 0.013 * k, cos(t * 63) * 0.013 * k) }
        if bt < 1.1 { let k = 1 - (bt - burst) / burst; return (sin(t * 90) * 0.059 * k, cos(t * 77) * 0.059 * k) }
        return (0, 0)
    }
}

// MARK: - Frame

struct NirMascotSpark: Equatable {
    var angle: Double
    var distance: Double
    var life: Double
}

/// A soft puff: sleep breath (`x` offset, size `s`), or angry steam (`side` -1/1).
struct NirMascotPuff: Equatable {
    var age: Double
    var x: Double
    var s: Double
    var side: Double = 1
}

/// The blast's fixed pieces: sparks (`a`ngle, speed `v`, size `s`, colour index) and smoke clouds.
struct NirBlastBit: Equatable {
    var a: Double
    var v: Double
    var s: Double
    var colour: Int
}

/// A soot flake shaken off after the blast, in body radii from the centre.
struct NirSootFlake: Equatable {
    var x: Double
    var y: Double
    var vy: Double
    var r: Double
    var life: Double
}

/// Everything the drawing needs for one frame. Distances in prototype pixels (`NirMascotGeometry.px`).
struct NirMascotFrame: Equatable {
    var t = 0.0
    var dt = 0.0
    var state: NirMascotState = .idle
    var expression: NirMascotExpression = .neutral
    /// Gaze, -1...1 each (unclamped spring value).
    var gazeX = 0.0, gazeY = 0.0
    /// Squash incl. breathing (positive = wider and flatter).
    var squash = 0.0
    /// Vertical lift spring and float, prototype pixels (negative = up).
    var lift = 0.0, float = 0.0
    /// Tilt in degrees.
    var tilt = 0.0
    /// Spring velocities (prototype px/s and degrees/s) so skins can lag and swing.
    var liftVelocity = 0.0, tiltVelocity = 0.0
    var blink = 0.0
    var eyeBob = 0.0
    /// Listening level that widens the ring and halo.
    var listen = 0.0
    var eyeOpacity = 1.0
    var sparks: [NirMascotSpark] = []
    /// Poke flip progress 0...1 (1 = no flip running).
    var flip = 1.0
    var reduced = false
    /// Asleep (after the yawn).
    var asleep = false

    // Smoothed pose: every state-dependent value eases to its new target, so no state change jumps.
    /// The expression being faded out, and how far the new one has faded in (0...1).
    var previousExpression: NirMascotExpression = .neutral
    var expressionMix = 1.0
    /// Ring size and height, in body radii; base angle in degrees; how much it sways (0...1).
    var ringRx = 1.55, ringRy = 0.32, ringOy = 0.34, ringAngle = -14.0, ringSway = 1.0
    /// Dash gap (fraction of the ring) and each ring's spin phase (integrated, so speed changes never jump).
    var ringGap = 0.0, ringPhase0 = 0.0, ringPhase1 = 0.0
    /// The long task's second ring, 0 (merged into the first) to 1 (fully apart).
    var secondRing = 0.0
    /// Fade-ins for the blush, the sleep z's and the error "?".
    var blush = 0.0, sleepZs = 0.0, question = 0.0

    // Listening.
    /// Concentration 0...1: soft raised brows, eyes a touch taller and closer.
    var focus = 0.0
    /// Ears 0 (tucked away) to 1 (out; springs past 1 as they pop), and each ear's angle in degrees.
    var ears = 0.0, earAngleLeft = -24.0, earAngleRight = 24.0

    // Needs you.
    /// 0...1 while needing you (bubble, blue ring, brows).
    var needA = 0.0
    /// The glance up at the bubble, 0...1.
    var needGlance = 0.0
    /// The last ping's progress 0...1 (1 = none running): ring flash, ripple, bell wiggle.
    var ping = 1.0

    // Faces with a mouth.
    /// The laughing "D" mouth, 0...1.
    var laugh = 0.0
    /// The "mic off" badge, 0...1.
    var micOff = 0.0
    /// A keystroke's little ring pulse, 0 (just typed) ... 1 (settled).
    var keyPulse = 1.0
    /// The yawn's mouth, 0...1.
    var yawn = 0.0
    /// Sleep breath puffs.
    var puffs: [NirMascotPuff] = []

    // Pokes.
    /// Quick pokes in the current run.
    var pokeCount = 0
    /// Angry 0...1 (red eyes, brows, warm tint, steam, tremble).
    var angry = 0.0
    /// Angry steam puffs.
    var steam: [NirMascotPuff] = []
    /// Seconds since the blast while it plays out (nil otherwise).
    var blast: Double?
    /// Burned 0...1, the heat swell 0...1, and the screen shake in body radii.
    var char = 0.0, swell = 0.0, shakeX = 0.0, shakeY = 0.0
    var blastSparks: [NirBlastBit] = []
    var blastSmoke: [NirBlastBit] = []
    var flakes: [NirSootFlake] = []
}

// MARK: - Engine

/// Steps the prototype's `brain` once per frame. Call `step(now:input:)` every frame, `poke()` on a
/// tap and `look(x:y:)` while a finger is on the mascot.
@MainActor
final class NirMascotEngine {
    static let sleepAfter = 14.0
    static let laughFor = NirPokeRun.giggleFor
    static let pointerHold = 1.4
    /// Needs you pings every 3.4 s; the first comes 0.5 s in.
    static let pingEvery = 3.4

    private(set) var rng: NirMascotRandom
    private var origin: Double?
    private var lastNow: Double?
    private(set) var t = 0.0

    private var gx = NirSpring(0, stiffness: 170, damping: 17)
    private var gy = NirSpring(0, stiffness: 170, damping: 17)
    private var sq = NirSpring(0, stiffness: 300, damping: 12)
    private var y = NirSpring(0, stiffness: 90, damping: 12)
    private var rot = NirSpring(0, stiffness: 60, damping: 10)
    private var earPop = NirSpring(0, stiffness: 140, damping: 11)
    private(set) var blink = NirBlinkScheduler()
    private(set) var syllables = NirSyllableEnvelope()
    private var eyeBob = 0.0
    private var mic = 0.0
    private var eyeOpacity = 0.0
    private var nextGaze = 0.0
    private var pointer: (x: Double, y: Double)?
    private var pointerT = -9.0
    private(set) var lastSeen = 0.0
    private(set) var pokeT = -9.0
    private(set) var pokes = NirPokeRun()
    private var flipT: Double?
    private var sparks: [NirMascotSpark] = []
    private var state: NirMascotState?
    /// A face held by hand (the preview's Face row); nil = automatic.
    var faceOverride: NirMascotExpression? {
        didSet { lastSeen = t }
    }
    private var sleepRequested = false

    // Smoothed pose (see `NirMascotFrame`).
    private var expression: NirMascotExpression?
    private var previousExpression: NirMascotExpression = .neutral
    private var expressionStart = -9.0
    private var ringRx = NirSpring(1.55, stiffness: 45, damping: 13.4)
    private var ringRy = NirSpring(0.32, stiffness: 45, damping: 13.4)
    private var ringOy = NirSpring(0.34, stiffness: 45, damping: 13.4)
    private var ringAngle = NirSpring(-14, stiffness: 45, damping: 13.4)
    private var ringSway = 1.0, ringGap = 0.0, spinSpeed = 0.12, secondRing = 0.0
    private var ringPhase0 = 0.0, ringPhase1 = 0.0
    private var blush = 0.0, sleepZs = 0.0, question = 0.0
    private var floatAmp = 6.0, floatPeriod = 2.8, floatPhase = 0.0
    private var quirk: (kind: NirMascotQuirk, start: Double, side: Double, forced: Bool)?
    private var nextQuirk = 3.0
    /// The quirk running now, if any (for tests and the preview).
    var currentQuirk: NirMascotQuirk? { quirk?.kind }

    // Listening.
    private var focus = 0.0
    private var leanSide = 1.0
    private var loudT: Double?
    private var pauseNodded = true
    private(set) var nodT = -9.0
    private var earTwitch: (side: Double, t: Double) = (1, -9)
    // Needs you.
    private var needA = 0.0
    private var nextPing: Double?
    private(set) var pingT: Double?
    private var needJitter = 0.0
    private var nextNeedJitter = 0.0
    // Mouths and sleep.
    private var laugh = 0.0
    private var micOff = 0.0
    private var wasMuted = false
    private var keyT = -9.0
    private var keyCount = 0
    private var typingNow = false
    private var yawn = 0.0
    private(set) var asleep = false
    /// Nothing is moving fast: asleep, or idle with no habit, poke, finger, typing or blast going on. The view draws these frames at 30 fps.
    private(set) var calm = false
    private var puffs: [NirMascotPuff] = []
    private var puffArmed = false
    // Angry and the blast.
    private var angry = 0.0
    private var steam: [NirMascotPuff] = []
    private var char = 0.0
    private var blastBurst = false
    private var blastSparks: [NirBlastBit] = []
    private var blastSmoke: [NirBlastBit] = []
    private var flakes: [NirSootFlake] = []

    /// When the next quirk comes: every 3.5 to 7 s while idle, less often while you are quiet.
    static func quirkInterval(listening: Bool, rng: inout NirMascotRandom) -> Double {
        listening ? rng.range(5, 9) : rng.range(3.5, 7)
    }

    /// Eases `value` toward `target` with time constant `tau` (seconds).
    private static func ease(_ value: inout Double, to target: Double, tau: Double, dt: Double) {
        value += (target - value) * (1 - exp(-dt / tau))
    }

    /// How long an eye-shape change takes to cross-fade (with a blink over it).
    static let expressionFade = 0.28
    static func smoothstep(_ x: Double) -> Double { let c = min(max(x, 0), 1); return c * c * (3 - 2 * c) }

    /// Ring targets for a state: (rx, ry, oy in body radii, base angle, sway, gap, spin rev/s).
    static func ringTargets(state: NirMascotState, sleepy: Bool) -> (rx: Double, ry: Double, oy: Double, angle: Double, sway: Double, gap: Double, spin: Double) {
        if sleepy { return (1.15, 0.2, 0.78, -4, 0, 0, 0.04) }
        let spin: Double = switch state {
        case .thinking: 1.6
        case .longTask: 0.9
        case .speaking: 0.35
        default: 0.12
        }
        let gap = state == .thinking || state == .longTask ? 0.16 : 0
        return (1.55, 0.32, 0.34, -14, 1, gap, spin)
    }

    init(seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        rng = NirMascotRandom(seed: seed)
    }

    // MARK: Input

    /// A tap: squash, hop, sparkles, the ring flips and it giggles; quick pokes escalate
    /// (`NirPokeRun`). Returns what happened so the view can buzz to match.
    @discardableResult
    func poke() -> NirPokeRun.Outcome {
        let outcome = pokes.poke(at: t)
        switch outcome {
        case .ignored:
            break
        case .blast:
            quirk = nil
            blastBurst = false
            lastSeen = t
            let colours = 4
            blastSparks = (0..<34).map { _ in
                NirBlastBit(a: rng.range(0, 2 * .pi), v: rng.range(0.7, 1.6), s: rng.range(0.5, 1.3), colour: Int(rng.range(0, Double(colours))))
            }
            blastSmoke = (0..<12).map { i in
                NirBlastBit(a: Double(i) / 12 * 2 * .pi + rng.range(-0.2, 0.2), v: rng.range(0.6, 1.1), s: rng.range(0.8, 1.3), colour: 0)
            }
            flakes = []
        case let .poke(n):
            pokeT = t
            flipT = t
            lastSeen = t
            quirk = nil
            sq.kick(2.2 + 0.35 * Double(min(4, n - 1)))
            y.kick(-90)
            for _ in 0..<8 { sparks.append(NirMascotSpark(angle: rng.range(0, 2 * .pi), distance: 0, life: 1)) }
        }
        return outcome
    }

    /// The finger, relative to the mascot (-1...1 each, like the prototype's mouse).
    func look(x: Double, y: Double) {
        pointer = (min(max(x, -1), 1), min(max(y, -1), 1))
        pointerT = t
        lastSeen = t
    }

    /// Plays a little habit now (the preview's Little habits row), whatever it is doing.
    func play(_ kind: NirMascotQuirk) {
        startQuirk(kind, forced: true)
        lastSeen = t
    }

    /// Falls asleep now (the preview's Sleep): idle, as if left alone for 14 s.
    func sleepNow() {
        faceOverride = nil
        sleepRequested = true
    }

    /// Forgets the poke run (the preview's Reset everything).
    func resetPokes() {
        pokes.reset()
        angry = 0; char = 0; steam = []; flakes = []
    }

    /// A key typed in the text box: a quick glance along the line, a tiny nod every few letters and
    /// a soft ring pulse.
    func keystroke() {
        keyT = t
        keyCount += 1
        lastSeen = t
        gx.target = rng.range(-0.25, 0.25)
        if keyCount % 3 == 0 { y.kick(-14); sq.kick(-0.25) }
    }

    /// A message sent: "got it!" - a happy squint and hop with a little burst of sparkles.
    func sent() {
        lastSeen = t
        quirk = nil
        startQuirk(.happy, forced: true)
        y.kick(-90); sq.kick(-1.2)
        flipT = t
        for _ in 0..<8 { sparks.append(NirMascotSpark(angle: rng.range(0, 2 * .pi), distance: 0, life: 1)) }
    }

    private func startQuirk(_ kind: NirMascotQuirk, forced: Bool) {
        quirk = (kind, t, rng.chance(0.5) ? 1 : -1, forced)
        switch kind {
        case .hop: y.kick(-70); sq.kick(-1)
        case .happy: y.kick(-40)
        case .gaze: blink.trigger(at: t + 0.5)
        default: break
        }
    }

    // MARK: Expression

    /// Automatic expression, the showcase's `autoFace()`: the blast and the poke run first, then a
    /// face held by hand, sleep, and the state's own face.
    static func expression(for state: NirMascotState, t: Double, lastSeen: Double, pokeT: Double,
                           pokes: NirPokeRun = NirPokeRun(), face: NirMascotExpression? = nil) -> NirMascotExpression {
        if let forced = pokes.face(at: t) { return forced }
        if t - pokeT < laughFor { return pokes.count > 5 ? .laughing : .happy }
        if let face { return face }
        if state == .idle, t - lastSeen > sleepAfter { return .sleepy }
        switch state {
        case .idle, .longTask: return .neutral
        case .listening: return .surprised
        case .thinking: return .curious
        case .speaking: return Int(floor(t / 2.2)) % 3 == 2 ? .happy : .neutral
        case .needsYou: return .excited
        case .error: return .confused
        }
    }

    // MARK: Gaze

    /// The next idle gaze target and when to pick again: the prototype's state-dependent wander,
    /// including quick double-takes (20 % of far looks hold only 0.15 to 0.3 s).
    static func nextGaze(state: NirMascotState, expression: NirMascotExpression, t: Double, held: Bool = false,
                         rng: inout NirMascotRandom) -> (x: Double, y: Double, next: Double) {
        switch state {
        case .thinking:
            let x = rng.range(0.5, 0.8)
            let sign: Double = rng.chance(0.7) ? 1 : -1
            let y = rng.range(-0.8, -0.55)
            return (x * sign, y, t + rng.range(0.9, 1.8))
        case .longTask:
            return (cos(t * 1.2) * 0.6, sin(t * 1.2) * 0.3 - 0.2, t + 0.1)
        case .listening, .speaking, .needsYou:
            let x = rng.range(-0.12, 0.12)
            let y = rng.range(-0.08, 0.1)
            return (x, y, t + rng.range(1.2, 2.4))
        case .idle, .error:
            if held { return (rng.range(-0.12, 0.12), rng.range(-0.08, 0.1), t + rng.range(1.2, 2.4)) }
            if expression == .sleepy { return (0, 0.25, t + 3) }
            let far = rng.chance(0.6)
            let x = far ? rng.range(-0.9, 0.9) : rng.range(-0.3, 0.3)
            let y = rng.range(-0.7, 0.5)
            let quick = rng.chance(0.2)
            let hold = quick ? rng.range(0.15, 0.3) : rng.range(0.6, 2.2)
            return (x, y, t + hold)
        }
    }

    /// An ear's angle in degrees: splayed 24° out, perking 10° upright as you speak up, plus any
    /// twitch or shake.
    static func earAngle(side: Double, listen: Double, twist: Double) -> Double {
        side * (24 - listen * 10) + twist * side
    }

    /// Needs you: the glance up at the bubble, 1.25 to 2.05 s after each ping.
    static func needGlance(sincePing ph: Double) -> Double {
        ph > 1.25 && ph < 2.05 ? sin((ph - 1.25) / 0.8 * .pi) : 0
    }

    // MARK: Step

    func step(now: Double, input: NirMascotInput, reduceMotion: Bool = false) -> NirMascotFrame {
        if origin == nil { origin = now }
        let dt = lastNow.map { min(0.05, max(0, now - $0)) } ?? 0
        lastNow = now
        t = now - (origin ?? now)
        // Muted while waiting (not while it thinks or answers): the mascot naps. Typing wakes it.
        let napping0 = input.muted && !input.typing && (input.state == .listening || input.state == .idle)
        let st: NirMascotState = napping0 ? .idle : (input.typing && (input.state == .listening || input.state == .idle) ? .idle : input.state)
        if napping0, !wasMuted { sleepRequested = true }
        if wasMuted, !input.muted {
            // Unmuted: wake up with a stretch of happiness and a hop.
            lastSeen = t
            asleep = false
            quirk = nil
            startQuirk(.happy, forced: true)
            y.kick(-70)
        }
        wasMuted = input.muted
        if napping0, t - lastSeen < Self.sleepAfter + 0.01, !sleepRequested, quirk?.kind != .stretch { lastSeen = t - Self.sleepAfter - 0.01 }
        if input.typing { lastSeen = t }
        typingNow = input.typing

        if state != st {
            let first = state == nil
            state = st
            lastSeen = t
            if !first, !reduceMotion { y.kick(-50); sq.kick(-0.8) }
            if st != .speaking { syllables.reset() }
        }
        if sleepRequested {
            sleepRequested = false
            if st == .idle { lastSeen = t - Self.sleepAfter - 0.01 }
        }

        let blastT = pokes.blastElapsed(at: t)
        let blasting = pokes.blasting(at: t)
        let exprT = reduceMotion && st == .speaking ? 0 : t
        var auto = Self.expression(for: st, t: exprT, lastSeen: lastSeen, pokeT: pokeT, pokes: pokes, face: faceOverride)
        if faceOverride == nil, t - pokeT > Self.laughFor, pokes.face(at: t) == nil {
            if input.typing, st == .idle { auto = .attentive }
            else if input.micUnavailable, input.state == .listening || input.state == .idle, auto == .surprised || auto == .neutral { auto = .sad }
        }

        // Falling asleep starts with a yawn and a stretch.
        let awake = !(st == .idle && t - lastSeen > Self.sleepAfter) || faceOverride != nil
        if !awake, !asleep {
            asleep = true
            if !reduceMotion, !blasting { startQuirk(.stretch, forced: true) }
        }
        if awake { asleep = false }

        // Quirks: only while idle and awake, or listening to silence; never under a finger, a laugh,
        // the angry run, the blast or a face held by hand. A played habit (or the yawn) runs to its end.
        let quietListening = st == .listening && input.level < 0.08
        let canQuirk = !reduceMotion && (st == .idle || quietListening) && auto != .sleepy && faceOverride == nil
            && t - pokeT > Self.laughFor && t - pointerT > Self.pointerHold && !blasting && !pokes.angry(at: t)
        calm = asleep || (st == .idle && quirk == nil && !blasting && !pokes.angry(at: t) && t - pokeT > Self.laughFor && t - pointerT > Self.pointerHold
                          && !typingNow && faceOverride == nil && micOff < 0.02 && !reduceMotion)
        if let q = quirk {
            let over = t - q.start > q.kind.length
            if over || blasting || (!q.forced && (!canQuirk || (quietListening && !q.kind.subtle))) {
                quirk = nil
                nextGaze = t
            }
        }
        if canQuirk, quirk == nil, t > nextQuirk {
            let kind = NirMascotQuirk.pick(subtleOnly: st == .listening, rng: &rng)
            startQuirk(kind, forced: false)
            nextQuirk = t + kind.length + Self.quirkInterval(listening: st == .listening, rng: &rng)
        }
        if !canQuirk, quirk == nil { nextQuirk = max(nextQuirk, t + 2) }
        var expr = auto
        if let q = quirk, let face = q.kind.expression, t - pokeT > Self.laughFor, !blasting, !pokes.angry(at: t) { expr = face }

        if expression != expr {
            if let old = expression, !reduceMotion {
                previousExpression = old
                expressionStart = t
                blink.trigger(at: t)
            }
            expression = expr
        }

        // Eyes fade in while connecting, then are fully present.
        let eyeTarget = input.connecting ? 0.55 : 1
        eyeOpacity = reduceMotion ? eyeTarget : eyeOpacity + (eyeTarget - eyeOpacity) * (1 - exp(-dt / 0.5))

        if reduceMotion { return stillFrame(state: st, expression: expr, input: input, blast: blastT) }

        // Needs you: a 3.4 s rhythm. A ping (hop, ring flash and ripple, bell wiggle), then it looks
        // at you, glances up at the bubble and looks back.
        Self.ease(&needA, to: st == .needsYou ? 1 : 0, tau: 0.3, dt: dt)
        var needGlance = 0.0
        if st == .needsYou {
            if nextPing == nil { nextPing = t + 0.5 }
            if let np = nextPing, t >= np {
                pingT = t
                nextPing = np + Self.pingEvery
                y.kick(-55); sq.kick(-0.8)
                blink.trigger(at: t + 0.1, double: true)
            }
            if let p = pingT { needGlance = Self.needGlance(sincePing: t - p) }
            if t > nextNeedJitter { needJitter = rng.range(-0.05, 0.05); nextNeedJitter = t + rng.range(1.2, 2.4) }
        } else {
            nextPing = nil
        }

        // Gaze: finger > needs you > state > curious wandering.
        if let pointer, t - pointerT < Self.pointerHold {
            gx.target = pointer.x; gy.target = pointer.y
        } else if typingNow, faceOverride == nil {
            gy.target = 0.72
            if t - keyT > 0.6 { gx.target = 0 }
        } else if micOff > 0.5, faceOverride == nil, st == .idle, !asleep, sin(t * 0.8) > 0.75 {
            gx.target = 0.8; gy.target = -0.55
        } else if st == .needsYou, faceOverride == nil {
            gx.target = needJitter + (0.78 - needJitter) * needGlance
            gy.target = -0.62 * needGlance
        } else if let q = quirk, let g = Self.quirkGaze(q.kind, progress: (t - q.start) / q.kind.length, side: q.side) {
            gx.target = g.x; gy.target = g.y
            if q.kind == .glance, t - q.start > q.kind.length * 0.55, t - q.start - dt <= q.kind.length * 0.55 { blink.trigger(at: t) }
        } else if t > nextGaze {
            let g = Self.nextGaze(state: st, expression: expr, t: t, held: faceOverride != nil, rng: &rng)
            gx.target = g.x; gy.target = g.y; nextGaze = g.next
        }
        gx.step(dt); gy.step(dt)

        blink.step(t: t, rng: &rng)

        // Speaking: the assistant's voice drives the eyes, with small hops on stressed syllables.
        var bobTarget = 0.0
        if st == .speaking {
            if syllables.step(level: input.level, t: t, dt: dt) { y.kick(-35); sq.kick(-0.6) }
            bobTarget = syllables.value
        }
        eyeBob += (bobTarget - eyeBob) * (1 - exp(-dt * 22))

        // Listening: follows your loudness, nods "mm-hmm" when you pause, and now and then switches
        // which side it leans towards when you start again.
        let micTarget = st == .listening ? min(max(input.level, 0), 1) : 0
        mic += (micTarget - mic) * (1 - exp(-dt / 0.06))
        let lis = mic
        if st == .listening {
            if input.level > 0.25 {
                if pauseNodded, rng.chance(0.35) { leanSide = -leanSide }
                loudT = t
                pauseNodded = false
            }
            if let l = loudT, t - l > 0.45, !pauseNodded {
                pauseNodded = true
                nodT = t
                blink.trigger(at: t + 0.08)
            }
            if rng.chance(dt * 0.35) { earTwitch = (rng.chance(0.5) ? -1 : 1, t) }
        } else {
            loudT = nil
            pauseNodded = true
        }
        Self.ease(&focus, to: st == .listening ? 1 : 0, tau: 0.4, dt: dt)
        let nodding = t - nodT < 0.55 ? sin((t - nodT) / 0.55 * .pi) : 0

        // Ears: out while listening (and on the 3rd+ quick poke), a spring pop.
        earPop.target = max(st == .listening ? 1 : 0, pokes.earsOut(at: t)); earPop.step(dt)

        // The blast: swell and tremble, burst, charred and dazed, then the soot shakes off.
        let bt = blastT ?? 99
        let ch = NirBlast.charTarget(bt)
        Self.ease(&char, to: ch.target, tau: ch.tau, dt: dt)
        let swell = NirBlast.swell(bt)
        let shakeOff = NirBlast.shakeOff(bt)
        if bt > 5.1, bt < 5.6, rng.chance(dt * 40) {
            flakes.append(NirSootFlake(x: rng.range(-0.8, 0.8), y: rng.range(-0.6, 0.7), vy: 0, r: rng.range(0.02, 0.05), life: 1))
        }
        for i in flakes.indices { flakes[i].vy += dt * 3; flakes[i].y += flakes[i].vy * dt; flakes[i].life -= dt * 0.9 }
        flakes.removeAll { $0.life <= 0 }
        if blastT != nil, bt >= NirBlast.burst, !blastBurst { blastBurst = true; sq.kick(-6); y.kick(-160) }

        // Angry: red eyes, brows, tint, steam from the top corners and a tremble.
        let isAngry = (expr == .angry && pokes.count > 10) || bt < NirBlast.burst
        Self.ease(&angry, to: isAngry ? 1 : 0, tau: isAngry ? 0.12 : 0.5, dt: dt)
        if angry > 0.4, rng.chance(dt * 9 * angry) {
            steam.append(NirMascotPuff(age: 0, x: rng.range(-0.1, 0.1), s: rng.range(0.8, 1.3), side: rng.chance(0.5) ? -1 : 1))
        }
        for i in steam.indices { steam[i].age += dt }
        steam.removeAll { $0.age >= 1.6 }

        let qb = quirk.map { Self.quirkBody($0.kind, progress: (t - $0.start) / $0.kind.length, side: $0.side) } ?? (tilt: 0, squash: 0, lift: 0, spin: 0)
        let napping = expr == .sleepy && quirk?.kind != .stretch
        let tremble = swell * sin(t * 60) * 6 + shakeOff * sin(t * 45) * 10 + char * sin(t * 2.2) * 3 + angry * sin(t * 38) * 3.5
        sq.target = (st == .listening ? lis * 0.09 : 0) + qb.squash; sq.step(dt)
        y.target = (st == .listening ? -10 + nodding * 16 : napping ? 12 : 0) + qb.lift; y.step(dt)
        rot.target = Self.tilt(state: st, expression: expr, leanSide: leanSide, needGlance: needGlance) + tremble + qb.tilt; rot.step(dt)

        let sleepy = napping
        Self.ease(&floatAmp, to: sleepy ? 3 : 6, tau: 0.8, dt: dt)
        Self.ease(&floatPeriod, to: sleepy ? 4.4 : 2.8, tau: 1.0, dt: dt)
        floatPhase += dt * 2 * .pi / floatPeriod
        let float = sin(floatPhase) * floatAmp

        // Ring, second ring and extras all ease to the new state's pose.
        let r = Self.ringTargets(state: st, sleepy: sleepy)
        ringRx.target = r.rx; ringRx.step(dt)
        ringRy.target = r.ry; ringRy.step(dt)
        ringOy.target = r.oy; ringOy.step(dt)
        ringAngle.target = r.angle; ringAngle.step(dt)
        Self.ease(&ringSway, to: r.sway, tau: 0.6, dt: dt)
        Self.ease(&ringGap, to: r.gap, tau: 0.3, dt: dt)
        Self.ease(&spinSpeed, to: r.spin + qb.spin, tau: 0.5, dt: dt)
        ringPhase0 = (ringPhase0 + spinSpeed * dt).truncatingRemainder(dividingBy: 1)
        ringPhase1 = (ringPhase1 - spinSpeed * dt).truncatingRemainder(dividingBy: 1)
        Self.ease(&secondRing, to: st == .longTask ? 1 : 0, tau: 0.35, dt: dt)
        Self.ease(&blush, to: expr.blushes ? 1 : 0, tau: 0.25, dt: dt)
        Self.ease(&sleepZs, to: sleepy ? 1 : 0, tau: 0.6, dt: dt)
        Self.ease(&question, to: st == .error ? 1 : 0, tau: 0.3, dt: dt)
        Self.ease(&laugh, to: expr == .laughing ? 1 : 0, tau: 0.08, dt: dt)
        Self.ease(&micOff, to: input.micUnavailable && (st == .idle || st == .listening) ? 1 : 0, tau: 0.3, dt: dt)
        let yawnTarget: Double = if let q = quirk, q.kind == .stretch {
            sin(min(max((t - q.start) / q.kind.length * 1.1, 0), 1) * .pi)
        } else { 0 }
        Self.ease(&yawn, to: yawnTarget, tau: 0.12, dt: dt)
        let breathe = sin(t * 2 * .pi / 3.3) * 0.018

        // Asleep: a soft puff of breath on every slow breath out.
        let breath = sin(floatPhase)
        if sleepy, sleepZs > 0.6, breath > 0.95, !puffArmed {
            puffArmed = true
            puffs.append(NirMascotPuff(age: 0, x: rng.range(-0.15, 0.15), s: rng.range(0.85, 1.15)))
        }
        if breath < 0 { puffArmed = false }
        for i in puffs.indices { puffs[i].age += dt }
        puffs.removeAll { $0.age >= 3.6 }

        for i in sparks.indices { sparks[i].distance += dt * 140; sparks[i].life -= dt * 1.5 }
        sparks.removeAll { $0.life <= 0 }

        var f = NirMascotFrame()
        f.t = t
        f.dt = dt
        f.state = st
        f.expression = expr
        f.gazeX = gx.value; f.gazeY = gy.value
        f.squash = sq.value + breathe
        f.lift = y.value
        f.float = float
        f.tilt = rot.value
        f.liftVelocity = y.velocity; f.tiltVelocity = rot.velocity
        f.blink = blink.value
        f.eyeBob = eyeBob
        f.listen = lis
        f.eyeOpacity = eyeOpacity
        f.sparks = sparks
        f.flip = flipT.map { min(max((t - $0) / 0.7, 0), 1) } ?? 1
        f.asleep = asleep
        f.focus = focus
        f.ears = earPop.value
        let shake = pokes.earShake(at: t)
        for side in [-1.0, 1.0] {
            let twitch = earTwitch.side == side && t - earTwitch.t < 0.35 ? sin((t - earTwitch.t) / 0.35 * .pi) * 12 : 0
            let tw = twitch + sin(t * 2 * .pi * shake.hz + (side > 0 ? 0 : .pi * 0.6)) * shake.amplitude
            let angle = Self.earAngle(side: side, listen: lis, twist: tw)
            if side < 0 { f.earAngleLeft = angle } else { f.earAngleRight = angle }
        }
        f.needA = needA
        f.needGlance = needGlance
        f.ping = pingT.map { min(max((t - $0) / 0.9, 0), 1) } ?? 1
        f.laugh = laugh
        f.micOff = micOff
        f.keyPulse = min(max((t - keyT) / 0.45, 0), 1)
        f.yawn = yawn
        f.puffs = puffs
        f.pokeCount = pokes.count
        f.angry = angry
        f.steam = steam
        f.blast = blastT
        f.char = char
        f.swell = blastT == nil ? 0 : swell
        if let blastT { let s = NirBlast.shake(blastT, t: t); f.shakeX = s.x; f.shakeY = s.y }
        if blastT != nil { f.blastSparks = blastSparks; f.blastSmoke = blastSmoke }
        f.flakes = flakes
        fillPose(&f, t: t)
        return f
    }

    private func fillPose(_ f: inout NirMascotFrame, t: Double) {
        f.previousExpression = previousExpression
        f.expressionMix = Self.smoothstep((t - expressionStart) / Self.expressionFade)
        f.ringRx = ringRx.value; f.ringRy = ringRy.value; f.ringOy = ringOy.value
        f.ringAngle = ringAngle.value; f.ringSway = ringSway
        f.ringGap = ringGap; f.ringPhase0 = ringPhase0; f.ringPhase1 = ringPhase1
        f.secondRing = secondRing
        f.blush = blush; f.sleepZs = sleepZs; f.question = question
    }

    /// Where a quirk looks (nil = keep wandering). `progress` is 0...1 through the quirk.
    static func quirkGaze(_ q: NirMascotQuirk, progress p: Double, side: Double) -> (x: Double, y: Double)? {
        switch q {
        case .glance: return p < 0.55 ? (0.9 * side, -0.15) : (0, 0)
        case .curious: return (0.55 * side, -0.6)
        case .gaze, .wink, .happy: return (0, 0)
        case .stretch: return (0, -0.3)
        case .hop, .spin: return nil
        }
    }

    /// A quirk's body: (tilt degrees, squash, lift px, extra ring spin rev/s), shaped to rise and fall
    /// over the quirk so it eases in and out.
    static func quirkBody(_ q: NirMascotQuirk, progress p: Double, side: Double) -> (tilt: Double, squash: Double, lift: Double, spin: Double) {
        let swell = sin(min(max(p, 0), 1) * .pi)          // 0 → 1 → 0
        switch q {
        case .curious: return (10 * side * swell, 0, 0, 0)
        case .stretch: return (0, -0.08 * swell, -8 * swell, 0)
        case .spin: return (0, 0, -4 * swell, 1.4 * swell)
        case .wink: return (-5 * side * swell, 0, 0, 0)
        case .happy: return (0, 0.03 * swell, 0, 0.2 * swell)
        case .glance: return (4 * side * swell, 0, 0, 0)
        case .gaze, .hop: return (0, 0, 0, 0)
        }
    }

    /// The head tilt for a state and face (degrees): needs you tips towards the bubble, listening
    /// leans towards the speaker's side.
    static func tilt(state: NirMascotState, expression: NirMascotExpression, leanSide: Double = 1, needGlance: Double = 0) -> Double {
        if state == .needsYou { return 3 + 9 * needGlance }
        if state == .error { return -12 }
        if state == .listening { return 7 * leanSide }
        if expression == .curious { return 8 }
        if expression == .shy { return -6 }
        if expression == .angry { return 4 }
        return 0
    }

    /// Reduce motion: no float, breathing, spin, hops, blinks or particles; the pose follows the state.
    private func stillFrame(state st: NirMascotState, expression expr: NirMascotExpression, input: NirMascotInput,
                            blast: Double?) -> NirMascotFrame {
        gx.velocity = 0; gy.velocity = 0
        switch st {
        case .thinking: gx.value = 0.6; gy.value = -0.65
        default: gx.value = 0; gy.value = expr == .sleepy ? 0.25 : 0
        }
        sq.target = 0; sq.settle()
        y.target = st == .listening ? -10 : expr == .sleepy ? 12 : 0; y.settle()
        rot.target = Self.tilt(state: st, expression: expr, leanSide: leanSide); rot.settle()
        sparks.removeAll(); puffs.removeAll(); steam.removeAll(); flakes.removeAll()
        quirk = nil
        flipT = nil
        eyeBob = 0

        var f = NirMascotFrame()
        f.t = 0
        f.state = st
        f.expression = expr
        f.gazeX = gx.value; f.gazeY = gy.value
        f.lift = y.value
        f.tilt = rot.value
        f.eyeOpacity = eyeOpacity
        let r = Self.ringTargets(state: st, sleepy: expr == .sleepy)
        ringRx.target = r.rx; ringRx.settle(); ringRy.target = r.ry; ringRy.settle()
        ringOy.target = r.oy; ringOy.settle(); ringAngle.target = r.angle; ringAngle.settle()
        ringSway = 0; ringGap = r.gap; secondRing = st == .longTask ? 1 : 0
        blush = expr.blushes ? 1 : 0; sleepZs = expr == .sleepy ? 1 : 0; question = st == .error ? 1 : 0
        focus = st == .listening ? 1 : 0
        needA = st == .needsYou ? 1 : 0
        laugh = expr == .laughing ? 1 : 0
        yawn = 0
        let bt = blast ?? 99
        angry = (expr == .angry && pokes.count > 10) || bt < NirBlast.burst ? 1 : 0
        char = NirBlast.charTarget(bt).target
        earPop.target = max(st == .listening ? 1 : 0, pokes.earsOut(at: t)); earPop.settle()
        expressionStart = -9
        fillPose(&f, t: 0)
        f.asleep = asleep
        f.focus = focus
        f.ears = earPop.value
        f.needA = needA
        f.laugh = laugh
        f.pokeCount = pokes.count
        f.angry = angry
        f.char = char
        f.reduced = true
        return f
    }
}

// MARK: - Geometry

/// The ring for one frame, in points. Angle in degrees, rotation about `center`.
struct NirRingGeometry: Equatable {
    var center: CGPoint
    var rx: Double
    /// Signed: the poke flip passes it through zero and back.
    var ry: Double
    var angle: Double
    /// Revolutions per second (negative = the other way).
    var spin: Double
    /// Fraction of the circumference left open (thinking and long task).
    var gap: Double
    /// Where the visible arc starts, as a fraction of the circumference.
    var phase: Double
    var opacity: Double
    var lineWidth: Double

    /// Ramanujan's ellipse perimeter, as the prototype computes it for the dash.
    var circumference: Double {
        let a = rx, b = abs(ry)
        return .pi * (3 * (a + b) - sqrt((3 * a + b) * (a + 3 * b)))
    }

    /// A point on the ring at parameter `theta` (radians), rotated like the ring.
    func point(at theta: Double, ry signedRy: Double? = nil) -> CGPoint {
        let mx = rx * cos(theta), my = (signedRy ?? ry) * sin(theta)
        let a = angle * .pi / 180
        return CGPoint(x: center.x + mx * cos(a) - my * sin(a), y: center.y + mx * sin(a) + my * cos(a))
    }
}

enum NirMascotGeometry {
    /// Body radius for a mascot drawn in place of a `SiriOrb` of this size.
    static func radius(size: Double) -> Double { size * 0.42 }

    /// One prototype pixel, in points: the prototype's phone preview drew R = 46.3 px.
    static func px(_ R: Double) -> Double { R / 46.3 }

    /// The prototype scaled its spring offsets by 0.9 on the phone.
    static let phoneScale = 0.9

    /// Body centre: the float and the lift spring move it.
    static func center(in canvas: CGSize, frame f: NirMascotFrame, R: Double) -> CGPoint {
        let u = px(R)
        return CGPoint(x: canvas.width / 2, y: canvas.height / 2 + (f.float + f.lift * phoneScale) * u)
    }

    /// The body outline: the superellipse (n = 2.8, x 0.93), squashed, with a tiny wobble.
    static func bodyPoints(center c: CGPoint, R: Double, squash sq: Double, t: Double, count: Int = 72) -> [CGPoint] {
        (0..<count).map { i in
            let a = Double(i) / Double(count) * 2 * .pi
            let co = cos(a), si = sin(a)
            var r = 1 / pow(pow(abs(co), 2.8) + pow(abs(si), 2.8), 1 / 2.8) * 0.93
            r *= 1 + 0.006 * sin(a * 3 + t * 2)
            return CGPoint(x: c.x + co * r * R * (1 + sq), y: c.y + si * r * R * (1 - sq))
        }
    }

    /// Body gradient angle (degrees): 135 with a slow drift that leans with the gaze.
    static func gradientAngle(t: Double, gazeX: Double) -> Double { 135 + sin(t * 0.35) * 12 + gazeX * 10 }

    /// SVG `gradientTransform="rotate(a .5 .5)"` on the default 0→1 horizontal vector, mapped into
    /// a bounding box: the start and end points of the body gradient.
    static func gradientPoints(angle: Double, in box: CGRect) -> (start: CGPoint, end: CGPoint) {
        let a = angle * .pi / 180
        func rotated(_ x: Double, _ y: Double) -> CGPoint {
            let dx = x - 0.5, dy = y - 0.5
            let rx = 0.5 + dx * cos(a) - dy * sin(a), ry = 0.5 + dx * sin(a) + dy * cos(a)
            return CGPoint(x: box.minX + rx * box.width, y: box.minY + ry * box.height)
        }
        return (rotated(0, 0), rotated(1, 0))
    }

    struct Eyes: Equatable {
        var left: CGPoint
        var right: CGPoint
        var width: Double
        var height: Double
        var foreLeft: Double
        var foreRight: Double
        /// Degrees.
        var lean: Double
        var spacing: Double
    }

    /// Eyes ride the surface toward the gaze, foreshorten near the edge and lean slightly.
    static func eyes(center c: CGPoint, R: Double, frame f: NirMascotFrame) -> Eyes {
        let gx = min(max(f.gazeX, -1), 1), gy = min(max(f.gazeY, -1), 1)
        let ex = gx * R * 0.48, ey = gy * R * 0.42 - R * 0.08
        let spacing = R * 0.34 * (1 - abs(gx) * 0.18) * (1 - 0.06 * f.focus)
        let ew = R * 0.16, eh = R * 0.36 * (1 + f.eyeBob * 0.18) * (1 + 0.1 * f.focus)
        let eyeY = c.y + ey - f.eyeBob * R * 0.06
        func fore(_ side: Double) -> Double { min(max(1 - pow(abs((ex + side * spacing) / R), 2.2) * 0.55, 0.35), 1) }
        return Eyes(left: CGPoint(x: c.x + ex - spacing, y: eyeY), right: CGPoint(x: c.x + ex + spacing, y: eyeY),
                    width: ew, height: eh, foreLeft: fore(-1), foreRight: fore(1), lean: gx * 10, spacing: spacing)
    }

    /// The second ring is drawn while it is fading in or out.
    static func ringCount(_ f: NirMascotFrame) -> Int { f.secondRing > 0.01 ? 2 : 1 }

    /// The ring at the waist; `index` 1 is the long task's mirrored second ring.
    static func ring(_ index: Int, center c: CGPoint, R: Double, frame f: NirMascotFrame) -> NirRingGeometry {
        let t = f.t
        // Everything here comes from the eased pose, so a state change glides instead of jumping.
        var rx = R * f.ringRx, ry = R * f.ringRy
        let oy = R * f.ringOy
        var ang = f.ringAngle + f.tilt * 0.8 + sin(t * 0.4) * 4 * f.ringSway
        if index == 1 {
            // The second ring peels away from the first as it fades in, then mirrors it.
            let mirrored = -ang + sin(t * 0.7) * 3
            ang += (mirrored - ang) * f.secondRing
            ry *= 1 - 0.15 * f.secondRing
        }
        rx *= 1 + f.listen * 0.14
        ry *= (1 + f.listen * 0.5) * (1 + f.eyeBob * 0.35) * (1 + (1 - f.keyPulse) * 0.3)
        ry *= cos(f.flip * 2 * .pi)
        let phase = index == 1 ? f.ringPhase1 : f.ringPhase0
        return NirRingGeometry(center: CGPoint(x: c.x, y: c.y + oy), rx: rx, ry: ry, angle: ang, spin: 0, gap: f.ringGap,
                                phase: phase, opacity: index == 1 ? 0.8 * f.secondRing : 1, lineWidth: R * 0.075)
    }

    /// Sleep "z"s: (position of the baseline start, font size, opacity).
    static func sleepZs(center c: CGPoint, R: Double, t: Double) -> [(origin: CGPoint, size: Double, opacity: Double)] {
        (0..<3).map { i in
            let p = (t * 0.33 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            return (CGPoint(x: c.x + R * 0.8 + p * R * 0.5, y: c.y - R * 0.7 - p * R * 0.9), R * 0.18 * (1 + p), 1 - p)
        }
    }
}
