/// What the assistant is doing, as the mascot needs to know it.
enum OrbState: Equatable {
    case idle, connecting, listening, thinking, speaking, error
}

/// One frame's worth of the assistant's state: the mascot maps it onto its expression every frame.
struct OrbSignal: Equatable {
    var state: OrbState = .idle
    /// Loudness of your voice, 0...1.
    var userLevel: Double = 0
    /// Loudness of the spoken answer, 0...1.
    var agentLevel: Double = 0
    var isMuted = false
    /// You are typing in the text box (the mascot looks down at it).
    var isTyping = false
    /// The microphone couldn't start (the mascot shows a "mic off" badge).
    var micUnavailable = false
    /// A safety question is waiting for you (the mascot pings and shows a bubble while it is idle).
    var needsYou = false
}
