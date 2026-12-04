import CoreGraphics
import Foundation

// The Nirmaya mascot's behaviour engine: springs, blinks, gaze, expressions, the syllable
// envelope and all geometry live here. Pure (no SwiftUI); `NirmayaMascotView` only draws a
// `NirmayaMascotFrame`. Shape: a superellipse body (n = 2.8, x 0.93) with a ring at its waist.

// MARK: - States and expressions

/// What the mascot is doing.
enum NirmayaMascotState: Equatable {
    /// Nothing needs you: floats, looks around, blinks; falls asleep after 14 s.
    case idle
    /// You're talking: ears pop out, round eyes and raised brows, leans in, nods in your pauses.
    case listening
    /// Working: the ring spins with a moving gap, eyes up and aside.
    case thinking
    /// Answering: eyes bob and the ring ripples with each syllable.
    case speaking
    /// A safety question is waiting: every 3.4 s a ping (hop, ring flash and ripple), then it looks
    /// at you and up at a notification bubble above its shoulder.
    case needsYou
    /// Something went wrong: confused eyes and a question mark.
    case error
}

/// The eye shapes the mascot uses. Automatic expression picks among them per state.
enum NirmayaMascotExpression: Equatable {
    case neutral, attentive, happy, excited, surprised, curious, confused, sad, wink, sleepy

    /// Rosy cheeks under the eyes.
    var blushes: Bool { self == .happy }
}

/// One frame of input: the state, the level that drives it (your mic while listening, the
/// assistant's output while speaking; ignored otherwise) and whether the session is connecting.
struct NirmayaMascotInput: Equatable {
    var state: NirmayaMascotState = .idle
    var level: Double = 0
    /// Connecting reads as idle with the eyes fading in.
    var connecting = false
    /// The mic is muted: Nirmaya naps (unless it is busy thinking or answering) and wakes when unmuted.
    var muted = false
    /// You are typing in the text box: Nirmaya looks down at it, watching.
    var typing = false
    /// The microphone couldn't start (permission, another app, a call): a small "mic off" badge.
    var micUnavailable = false

    /// The assistant's `OrbState` mapped onto the mascot: connecting is idle with the eyes fading
    /// in, listening follows your mic, speaking follows the assistant's voice. A waiting safety
    /// question shows as `needsYou` whenever nothing else is going on.
    static func from(_ state: OrbState, userLevel: Double, agentLevel: Double, muted: Bool = false,
                     typing: Bool = false, micUnavailable: Bool = false, needsYou: Bool = false) -> NirmayaMascotInput {
        var input = base(state, userLevel: userLevel, agentLevel: agentLevel)
        if needsYou, input.state == .idle { input.state = .needsYou }
        input.muted = muted
        input.typing = typing
        input.micUnavailable = micUnavailable
        return input
    }

    private static func base(_ state: OrbState, userLevel: Double, agentLevel: Double) -> NirmayaMascotInput {
        switch state {
        case .idle: return NirmayaMascotInput(state: .idle)
        case .connecting: return NirmayaMascotInput(state: .idle, connecting: true)
        case .listening: return NirmayaMascotInput(state: .listening, level: userLevel)
        case .thinking: return NirmayaMascotInput(state: .thinking)
        case .speaking: return NirmayaMascotInput(state: .speaking, level: agentLevel)
        case .error: return NirmayaMascotInput(state: .error)
        }
    }
}

// MARK: - Randomness

/// SplitMix64: small, fast and seedable.
struct NirmayaMascotRandom {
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

    /// Uniform in [a, b).
    mutating func range(_ a: Double, _ b: Double) -> Double { a + next() * (b - a) }

    /// True with probability `p`.
    mutating func chance(_ p: Double) -> Bool { next() < p }
}

// MARK: - Springs

/// A damped spring: `vel += (k (t - v) - d vel) dt; v += vel dt`.
struct NirmayaSpring: Equatable {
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
struct NirmayaBlinkScheduler: Equatable {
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
    mutating func step(t: Double, rng: inout NirmayaMascotRandom) -> Double {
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

/// Turns the assistant's real output level into a syllable envelope: a fast attack,
/// a softer release, and a hop whenever a stressed syllable peaks.
struct NirmayaSyllableEnvelope: Equatable {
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

// MARK: - Quirks

/// Little things the mascot does on its own while nothing is asked of it, so it feels alive
/// rather than parked: each one eases in and out through the same springs as a state change.
enum NirmayaMascotQuirk: CaseIterable, Equatable {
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
    var expression: NirmayaMascotExpression? {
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

    static func pick(subtleOnly: Bool, rng: inout NirmayaMascotRandom) -> NirmayaMascotQuirk {
        let pool = allCases.filter { !subtleOnly || $0.subtle }
        var r = rng.range(0, pool.map(\.weight).reduce(0, +))
        for q in pool { r -= q.weight; if r < 0 { return q } }
        return pool[pool.count - 1]
    }
}

// MARK: - Frame

struct NirmayaMascotSpark: Equatable {
    var angle: Double
    var distance: Double
    var life: Double
}

/// A soft puff of sleep breath (`x` offset, size `s`).
struct NirmayaMascotPuff: Equatable {
    var age: Double
    var x: Double
    var s: Double
}

/// Everything the drawing needs for one frame. Distances in layout units (`NirmayaMascotGeometry.px`).
struct NirmayaMascotFrame: Equatable {
    var t = 0.0
    var state: NirmayaMascotState = .idle
    var expression: NirmayaMascotExpression = .neutral
    /// Gaze, -1...1 each (unclamped spring value).
    var gazeX = 0.0, gazeY = 0.0
    /// Squash incl. breathing (positive = wider and flatter).
    var squash = 0.0
    /// Vertical lift spring and float, layout units (negative = up).
    var lift = 0.0, float = 0.0
    /// Tilt in degrees.
    var tilt = 0.0
    var blink = 0.0
    var eyeBob = 0.0
    /// Listening level that widens the ring.
    var listen = 0.0
    var eyeOpacity = 1.0
    var sparks: [NirmayaMascotSpark] = []
    /// Ring flip progress 0...1 (1 = no flip running).
    var flip = 1.0

    // Smoothed pose: every state-dependent value eases to its new target, so no state change jumps.
    /// The expression being faded out, and how far the new one has faded in (0...1).
    var previousExpression: NirmayaMascotExpression = .neutral
    var expressionMix = 1.0
    /// Ring size and height, in body radii; base angle in degrees; how much it sways (0...1).
    var ringRx = 1.55, ringRy = 0.32, ringOy = 0.34, ringAngle = -14.0, ringSway = 1.0
    /// Dash gap (fraction of the ring) and the spin phase (integrated, so speed changes never jump).
    var ringGap = 0.0, ringPhase = 0.0
    /// Fade-ins for the blush, the sleep z's and the error "?".
    var blush = 0.0, sleepZs = 0.0, question = 0.0

    // Listening.
    /// Concentration 0...1: soft raised brows, eyes a touch taller and closer.
    var focus = 0.0
    /// Ears 0 (tucked away) to 1 (out; springs past 1 as they pop), and each ear's angle in degrees.
    var ears = 0.0, earAngleLeft = -24.0, earAngleRight = 24.0

    // Needs you.
    /// 0...1 while a safety question waits (bubble, ring flash, brows).
    var needA = 0.0
    /// The glance up at the bubble, 0...1.
    var needGlance = 0.0
    /// The last ping's progress 0...1 (1 = none running): ring flash, ripple, bell wiggle.
    var ping = 1.0

    /// The "mic off" badge, 0...1.
    var micOff = 0.0
    /// A keystroke's little ring pulse, 0 (just typed) ... 1 (settled).
    var keyPulse = 1.0
    /// The yawn's mouth, 0...1.
    var yawn = 0.0
    /// Sleep breath puffs.
    var puffs: [NirmayaMascotPuff] = []
}

// MARK: - Engine

/// Steps the brain once per frame. Call `step(now:input:)` every frame.
@MainActor
final class NirmayaMascotEngine {
    static let sleepAfter = 14.0
    /// Needs you pings every 3.4 s; the first comes 0.5 s in.
    static let pingEvery = 3.4

    private var rng: NirmayaMascotRandom
    private var origin: Double?
    private var lastNow: Double?
    private var t = 0.0

    private var gx = NirmayaSpring(0, stiffness: 170, damping: 17)
    private var gy = NirmayaSpring(0, stiffness: 170, damping: 17)
    private var sq = NirmayaSpring(0, stiffness: 300, damping: 12)
    private var y = NirmayaSpring(0, stiffness: 90, damping: 12)
    private var rot = NirmayaSpring(0, stiffness: 60, damping: 10)
    private var earPop = NirmayaSpring(0, stiffness: 140, damping: 11)
    private var blink = NirmayaBlinkScheduler()
    private var syllables = NirmayaSyllableEnvelope()
    private var eyeBob = 0.0
    private var mic = 0.0
    private var eyeOpacity = 0.0
    private var nextGaze = 0.0
    private var lastSeen = 0.0
    private var flipT: Double?
    private var sparks: [NirmayaMascotSpark] = []
    private var state: NirmayaMascotState?
    private var sleepRequested = false

    // Smoothed pose (see `NirmayaMascotFrame`).
    private var expression: NirmayaMascotExpression?
    private var previousExpression: NirmayaMascotExpression = .neutral
    private var expressionStart = -9.0
    private var ringRx = NirmayaSpring(1.55, stiffness: 45, damping: 13.4)
    private var ringRy = NirmayaSpring(0.32, stiffness: 45, damping: 13.4)
    private var ringOy = NirmayaSpring(0.34, stiffness: 45, damping: 13.4)
    private var ringAngle = NirmayaSpring(-14, stiffness: 45, damping: 13.4)
    private var ringSway = 1.0, ringGap = 0.0, spinSpeed = 0.12
    private var ringPhase = 0.0
    private var blush = 0.0, sleepZs = 0.0, question = 0.0
    private var floatAmp = 6.0, floatPeriod = 2.8, floatPhase = 0.0
    private var quirk: (kind: NirmayaMascotQuirk, start: Double, side: Double, forced: Bool)?
    private var nextQuirk = 3.0

    // Listening.
    private var focus = 0.0
    private var leanSide = 1.0
    private var loudT: Double?
    private var pauseNodded = true
    private var nodT = -9.0
    private var earTwitch: (side: Double, t: Double) = (1, -9)
    // Needs you.
    private var needA = 0.0
    private var nextPing: Double?
    private var pingT: Double?
    private var needJitter = 0.0
    private var nextNeedJitter = 0.0
    // Mouth and sleep.
    private var micOff = 0.0
    private var wasMuted = false
    private var keyT = -9.0
    private var keyCount = 0
    private var typingNow = false
    private var yawn = 0.0
    private var asleep = false
    private var puffs: [NirmayaMascotPuff] = []
    private var puffArmed = false

    /// When the next quirk comes: every 3.5 to 7 s while idle, less often while you are quiet.
    private static func quirkInterval(listening: Bool, rng: inout NirmayaMascotRandom) -> Double {
        listening ? rng.range(5, 9) : rng.range(3.5, 7)
    }

    /// Eases `value` toward `target` with time constant `tau` (seconds).
    private static func ease(_ value: inout Double, to target: Double, tau: Double, dt: Double) {
        value += (target - value) * (1 - exp(-dt / tau))
    }

    /// How long an eye-shape change takes to cross-fade (with a blink over it).
    private static let expressionFade = 0.28
    private static func smoothstep(_ x: Double) -> Double { let c = min(max(x, 0), 1); return c * c * (3 - 2 * c) }

    /// Ring targets for a state: (rx, ry, oy in body radii, base angle, sway, gap, spin rev/s).
    private static func ringTargets(state: NirmayaMascotState, sleepy: Bool) -> (rx: Double, ry: Double, oy: Double, angle: Double, sway: Double, gap: Double, spin: Double) {
        if sleepy { return (1.15, 0.2, 0.78, -4, 0, 0, 0.04) }
        let spin: Double = switch state {
        case .thinking: 1.6
        case .speaking: 0.35
        default: 0.12
        }
        let gap = state == .thinking ? 0.16 : 0
        return (1.55, 0.32, 0.34, -14, 1, gap, spin)
    }

    init(seed: UInt64 = UInt64.random(in: 1...UInt64.max)) {
        rng = NirmayaMascotRandom(seed: seed)
    }

    // MARK: Input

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
        for _ in 0..<8 { sparks.append(NirmayaMascotSpark(angle: rng.range(0, 2 * .pi), distance: 0, life: 1)) }
        NirmayaMascotHaptics.sent()
    }

    private func startQuirk(_ kind: NirmayaMascotQuirk, forced: Bool) {
        quirk = (kind, t, rng.chance(0.5) ? 1 : -1, forced)
        switch kind {
        case .hop: y.kick(-70); sq.kick(-1)
        case .happy: y.kick(-40)
        case .gaze: blink.trigger(at: t + 0.5)
        default: break
        }
    }

    // MARK: Expression

    /// Automatic expression: sleep, then the state's own face.
    private static func expression(for state: NirmayaMascotState, t: Double, lastSeen: Double) -> NirmayaMascotExpression {
        if state == .idle, t - lastSeen > sleepAfter { return .sleepy }
        switch state {
        case .idle: return .neutral
        case .listening: return .surprised
        case .thinking: return .curious
        case .speaking: return Int(floor(t / 2.2)) % 3 == 2 ? .happy : .neutral
        case .needsYou: return .excited
        case .error: return .confused
        }
    }

    // MARK: Gaze

    /// The next idle gaze target and when to pick again: the state-dependent wander, including
    /// quick double-takes (20 % of far looks hold only 0.15 to 0.3 s).
    private static func nextGaze(state: NirmayaMascotState, expression: NirmayaMascotExpression, t: Double,
                                 rng: inout NirmayaMascotRandom) -> (x: Double, y: Double, next: Double) {
        switch state {
        case .thinking:
            let x = rng.range(0.5, 0.8)
            let sign: Double = rng.chance(0.7) ? 1 : -1
            let y = rng.range(-0.8, -0.55)
            return (x * sign, y, t + rng.range(0.9, 1.8))
        case .listening, .speaking, .needsYou:
            let x = rng.range(-0.12, 0.12)
            let y = rng.range(-0.08, 0.1)
            return (x, y, t + rng.range(1.2, 2.4))
        case .idle, .error:
            if expression == .sleepy { return (0, 0.25, t + 3) }
            let far = rng.chance(0.6)
            let x = far ? rng.range(-0.9, 0.9) : rng.range(-0.3, 0.3)
            let y = rng.range(-0.7, 0.5)
            let quick = rng.chance(0.2)
            let hold = quick ? rng.range(0.15, 0.3) : rng.range(0.6, 2.2)
            return (x, y, t + hold)
        }
    }

    /// An ear's angle in degrees: splayed 24° out, perking 10° upright as you speak up, plus any twitch.
    private static func earAngle(side: Double, listen: Double, twist: Double) -> Double {
        side * (24 - listen * 10) + twist * side
    }

    /// Needs you: the glance up at the bubble, 1.25 to 2.05 s after each ping.
    private static func needGlance(sincePing ph: Double) -> Double {
        ph > 1.25 && ph < 2.05 ? sin((ph - 1.25) / 0.8 * .pi) : 0
    }

    // MARK: Step

    func step(now: Double, input: NirmayaMascotInput, reduceMotion: Bool = false) -> NirmayaMascotFrame {
        if origin == nil { origin = now }
        let dt = lastNow.map { min(0.05, max(0, now - $0)) } ?? 0
        lastNow = now
        t = now - (origin ?? now)
        // Muted while waiting (not while it thinks or answers): Nirmaya naps. Typing wakes it.
        let napping0 = input.muted && !input.typing && (input.state == .listening || input.state == .idle)
        let st: NirmayaMascotState = napping0 ? .idle : (input.typing && (input.state == .listening || input.state == .idle) ? .idle : input.state)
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
            if !first { NirmayaMascotHaptics.state(st) }
            if st != .speaking { syllables.reset() }
        }
        if sleepRequested {
            sleepRequested = false
            if st == .idle { lastSeen = t - Self.sleepAfter - 0.01 }
        }

        let exprT = reduceMotion && st == .speaking ? 0 : t
        var auto = Self.expression(for: st, t: exprT, lastSeen: lastSeen)
        if input.typing, st == .idle { auto = .attentive }
        else if input.micUnavailable, input.state == .listening || input.state == .idle, auto == .surprised || auto == .neutral { auto = .sad }

        // Falling asleep starts with a yawn and a stretch.
        let awake = !(st == .idle && t - lastSeen > Self.sleepAfter)
        if !awake, !asleep {
            asleep = true
            if !reduceMotion { startQuirk(.stretch, forced: true) }
        }
        if awake { asleep = false }

        // Quirks: only while idle and awake, or listening to silence. A played habit (or the yawn)
        // runs to its end.
        let quietListening = st == .listening && input.level < 0.08
        let canQuirk = !reduceMotion && (st == .idle || quietListening) && auto != .sleepy
        if let q = quirk {
            let over = t - q.start > q.kind.length
            if over || (!q.forced && (!canQuirk || (quietListening && !q.kind.subtle))) {
                quirk = nil
                nextGaze = t
            }
        }
        if canQuirk, quirk == nil, t > nextQuirk {
            let kind = NirmayaMascotQuirk.pick(subtleOnly: st == .listening, rng: &rng)
            startQuirk(kind, forced: false)
            nextQuirk = t + kind.length + Self.quirkInterval(listening: st == .listening, rng: &rng)
        }
        if !canQuirk, quirk == nil { nextQuirk = max(nextQuirk, t + 2) }
        var expr = auto
        if let q = quirk, let face = q.kind.expression { expr = face }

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

        if reduceMotion { return stillFrame(state: st, expression: expr) }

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
                NirmayaMascotHaptics.ping()
            }
            if let p = pingT { needGlance = Self.needGlance(sincePing: t - p) }
            if t > nextNeedJitter { needJitter = rng.range(-0.05, 0.05); nextNeedJitter = t + rng.range(1.2, 2.4) }
        } else {
            nextPing = nil
        }

        // Gaze: typing > mic off > needs you > quirk > state > curious wandering.
        if typingNow {
            gy.target = 0.72
            if t - keyT > 0.6 { gx.target = 0 }
        } else if micOff > 0.5, st == .idle, !asleep, sin(t * 0.8) > 0.75 {
            gx.target = 0.8; gy.target = -0.55
        } else if st == .needsYou {
            gx.target = needJitter + (0.78 - needJitter) * needGlance
            gy.target = -0.62 * needGlance
        } else if let q = quirk, let g = Self.quirkGaze(q.kind, progress: (t - q.start) / q.kind.length, side: q.side) {
            gx.target = g.x; gy.target = g.y
            if q.kind == .glance, t - q.start > q.kind.length * 0.55, t - q.start - dt <= q.kind.length * 0.55 { blink.trigger(at: t) }
        } else if t > nextGaze {
            let g = Self.nextGaze(state: st, expression: expr, t: t, rng: &rng)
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

        // Ears: out while listening, a spring pop.
        earPop.target = st == .listening ? 1 : 0; earPop.step(dt)

        let qb = quirk.map { Self.quirkBody($0.kind, progress: (t - $0.start) / $0.kind.length, side: $0.side) } ?? (tilt: 0, squash: 0, lift: 0, spin: 0)
        let napping = expr == .sleepy && quirk?.kind != .stretch
        sq.target = (st == .listening ? lis * 0.09 : 0) + qb.squash; sq.step(dt)
        y.target = (st == .listening ? -10 + nodding * 16 : napping ? 12 : 0) + qb.lift; y.step(dt)
        rot.target = Self.tilt(state: st, expression: expr, leanSide: leanSide, needGlance: needGlance) + qb.tilt; rot.step(dt)

        let sleepy = napping
        Self.ease(&floatAmp, to: sleepy ? 3 : 6, tau: 0.8, dt: dt)
        Self.ease(&floatPeriod, to: sleepy ? 4.4 : 2.8, tau: 1.0, dt: dt)
        floatPhase += dt * 2 * .pi / floatPeriod
        let float = sin(floatPhase) * floatAmp

        // The ring and extras all ease to the new state's pose.
        let r = Self.ringTargets(state: st, sleepy: sleepy)
        ringRx.target = r.rx; ringRx.step(dt)
        ringRy.target = r.ry; ringRy.step(dt)
        ringOy.target = r.oy; ringOy.step(dt)
        ringAngle.target = r.angle; ringAngle.step(dt)
        Self.ease(&ringSway, to: r.sway, tau: 0.6, dt: dt)
        Self.ease(&ringGap, to: r.gap, tau: 0.3, dt: dt)
        Self.ease(&spinSpeed, to: r.spin + qb.spin, tau: 0.5, dt: dt)
        ringPhase = (ringPhase + spinSpeed * dt).truncatingRemainder(dividingBy: 1)
        Self.ease(&blush, to: expr.blushes ? 1 : 0, tau: 0.25, dt: dt)
        Self.ease(&sleepZs, to: sleepy ? 1 : 0, tau: 0.6, dt: dt)
        Self.ease(&question, to: st == .error ? 1 : 0, tau: 0.3, dt: dt)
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
            puffs.append(NirmayaMascotPuff(age: 0, x: rng.range(-0.15, 0.15), s: rng.range(0.85, 1.15)))
        }
        if breath < 0 { puffArmed = false }
        for i in puffs.indices { puffs[i].age += dt }
        puffs.removeAll { $0.age >= 3.6 }

        for i in sparks.indices { sparks[i].distance += dt * 140; sparks[i].life -= dt * 1.5 }
        sparks.removeAll { $0.life <= 0 }

        var f = NirmayaMascotFrame()
        f.t = t
        f.state = st
        f.expression = expr
        f.gazeX = gx.value; f.gazeY = gy.value
        f.squash = sq.value + breathe
        f.lift = y.value
        f.float = float
        f.tilt = rot.value
        f.blink = blink.value
        f.eyeBob = eyeBob
        f.listen = lis
        f.eyeOpacity = eyeOpacity
        f.sparks = sparks
        f.flip = flipT.map { min(max((t - $0) / 0.7, 0), 1) } ?? 1
        f.focus = focus
        f.ears = earPop.value
        for side in [-1.0, 1.0] {
            let twitch = earTwitch.side == side && t - earTwitch.t < 0.35 ? sin((t - earTwitch.t) / 0.35 * .pi) * 12 : 0
            let angle = Self.earAngle(side: side, listen: lis, twist: twitch)
            if side < 0 { f.earAngleLeft = angle } else { f.earAngleRight = angle }
        }
        f.needA = needA
        f.needGlance = needGlance
        f.ping = pingT.map { min(max((t - $0) / 0.9, 0), 1) } ?? 1
        f.micOff = micOff
        f.keyPulse = min(max((t - keyT) / 0.45, 0), 1)
        f.yawn = yawn
        f.puffs = puffs
        fillPose(&f, t: t)
        return f
    }

    private func fillPose(_ f: inout NirmayaMascotFrame, t: Double) {
        f.previousExpression = previousExpression
        f.expressionMix = Self.smoothstep((t - expressionStart) / Self.expressionFade)
        f.ringRx = ringRx.value; f.ringRy = ringRy.value; f.ringOy = ringOy.value
        f.ringAngle = ringAngle.value; f.ringSway = ringSway
        f.ringGap = ringGap; f.ringPhase = ringPhase
        f.blush = blush; f.sleepZs = sleepZs; f.question = question
    }

    /// Where a quirk looks (nil = keep wandering). `progress` is 0...1 through the quirk.
    private static func quirkGaze(_ q: NirmayaMascotQuirk, progress p: Double, side: Double) -> (x: Double, y: Double)? {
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
    private static func quirkBody(_ q: NirmayaMascotQuirk, progress p: Double, side: Double) -> (tilt: Double, squash: Double, lift: Double, spin: Double) {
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
    private static func tilt(state: NirmayaMascotState, expression: NirmayaMascotExpression, leanSide: Double = 1, needGlance: Double = 0) -> Double {
        if state == .needsYou { return 3 + 9 * needGlance }
        if state == .error { return -12 }
        if state == .listening { return 7 * leanSide }
        if expression == .curious { return 8 }
        return 0
    }

    /// Reduce motion: no float, breathing, spin, hops, blinks or particles; the pose follows the state.
    private func stillFrame(state st: NirmayaMascotState, expression expr: NirmayaMascotExpression) -> NirmayaMascotFrame {
        gx.velocity = 0; gy.velocity = 0
        switch st {
        case .thinking: gx.value = 0.6; gy.value = -0.65
        default: gx.value = 0; gy.value = expr == .sleepy ? 0.25 : 0
        }
        sq.target = 0; sq.settle()
        y.target = st == .listening ? -10 : expr == .sleepy ? 12 : 0; y.settle()
        rot.target = Self.tilt(state: st, expression: expr, leanSide: leanSide); rot.settle()
        sparks.removeAll(); puffs.removeAll()
        quirk = nil
        flipT = nil
        eyeBob = 0

        var f = NirmayaMascotFrame()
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
        ringSway = 0; ringGap = r.gap
        blush = expr.blushes ? 1 : 0; sleepZs = expr == .sleepy ? 1 : 0; question = st == .error ? 1 : 0
        focus = st == .listening ? 1 : 0
        needA = st == .needsYou ? 1 : 0
        yawn = 0
        earPop.target = st == .listening ? 1 : 0; earPop.settle()
        expressionStart = -9
        fillPose(&f, t: 0)
        f.focus = focus
        f.ears = earPop.value
        f.needA = needA
        return f
    }
}

// MARK: - Geometry

/// The ring for one frame, in points. Angle in degrees, rotation about `center`.
struct NirmayaRingGeometry: Equatable {
    var center: CGPoint
    var rx: Double
    /// Signed: the ring flip passes it through zero and back.
    var ry: Double
    var angle: Double
    /// Fraction of the circumference left open (thinking and long task).
    var gap: Double
    /// Where the visible arc starts, as a fraction of the circumference.
    var phase: Double
    var lineWidth: Double
}

enum NirmayaMascotGeometry {
    /// Body radius for a mascot drawn at this size.
    static func radius(size: Double) -> Double { size * 0.42 }

    /// One layout unit, in points: the design was drawn with R = 46.3.
    static func px(_ R: Double) -> Double { R / 46.3 }

    /// Spring offsets are scaled by 0.9 on a phone.
    static let phoneScale = 0.9

    /// Body centre: the float and the lift spring move it.
    static func center(in canvas: CGSize, frame f: NirmayaMascotFrame, R: Double) -> CGPoint {
        let u = px(R)
        return CGPoint(x: canvas.width / 2, y: canvas.height / 2 + (f.float + f.lift * phoneScale) * u)
    }

    /// The body outline: the body superellipse (n = 2.8, x 0.93), squashed, with a tiny wobble.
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
    static func eyes(center c: CGPoint, R: Double, frame f: NirmayaMascotFrame) -> Eyes {
        let gx = min(max(f.gazeX, -1), 1), gy = min(max(f.gazeY, -1), 1)
        let ex = gx * R * 0.48, ey = gy * R * 0.42 - R * 0.08
        let spacing = R * 0.34 * (1 - abs(gx) * 0.18) * (1 - 0.06 * f.focus)
        let ew = R * 0.16, eh = R * 0.36 * (1 + f.eyeBob * 0.18) * (1 + 0.1 * f.focus)
        let eyeY = c.y + ey - f.eyeBob * R * 0.06
        func fore(_ side: Double) -> Double { min(max(1 - pow(abs((ex + side * spacing) / R), 2.2) * 0.55, 0.35), 1) }
        return Eyes(left: CGPoint(x: c.x + ex - spacing, y: eyeY), right: CGPoint(x: c.x + ex + spacing, y: eyeY),
                    width: ew, height: eh, foreLeft: fore(-1), foreRight: fore(1), lean: gx * 10, spacing: spacing)
    }

    /// The ring at the waist.
    static func ring(center c: CGPoint, R: Double, frame f: NirmayaMascotFrame) -> NirmayaRingGeometry {
        let t = f.t
        // Everything here comes from the eased pose, so a state change glides instead of jumping.
        var rx = R * f.ringRx, ry = R * f.ringRy
        let oy = R * f.ringOy
        let ang = f.ringAngle + f.tilt * 0.8 + sin(t * 0.4) * 4 * f.ringSway
        rx *= 1 + f.listen * 0.14
        ry *= (1 + f.listen * 0.5) * (1 + f.eyeBob * 0.35) * (1 + (1 - f.keyPulse) * 0.3)
        ry *= cos(f.flip * 2 * .pi)
        return NirmayaRingGeometry(center: CGPoint(x: c.x, y: c.y + oy), rx: rx, ry: ry, angle: ang, gap: f.ringGap,
                                   phase: f.ringPhase, lineWidth: R * 0.075)
    }

    /// Sleep "z"s: (position of the baseline start, font size, opacity).
    static func sleepZs(center c: CGPoint, R: Double, t: Double) -> [(origin: CGPoint, size: Double, opacity: Double)] {
        (0..<3).map { i in
            let p = (t * 0.33 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            return (CGPoint(x: c.x + R * 0.8 + p * R * 0.5, y: c.y - R * 0.7 - p * R * 0.9), R * 0.18 * (1 + p), 1 - p)
        }
    }
}
