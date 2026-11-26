import SwiftUI

/// The first second of the app: deep pine, the flat Nirmaya mascot wakes (its eyes open, the ring swings round once, a small
/// hello hop), then the wordmark fades in under it. It continues the static launch screen (same pine), so there is no white flash.
/// `still` draws the finished frame without any motion: it is what the app shows if the saved session is still being checked
/// when the animation ends, so the hand over is seamless.
struct SplashView: View {
    /// Draw the finished frame and stop.
    var still = false
    /// Total animation time. The caller fades the view out after this.
    static let length = 1.25

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var engine = NirmayaMascotEngine()

    /// DEBUG: `-splashat <ms>` freezes the animation at that moment so a screenshot can show it.
    private var frozen: Double? { Launch.value("-splashat").flatMap(Double.init).map { $0 / 1000 } }

    var body: some View {
        TimelineView(.animation(paused: still || frozen != nil)) { context in
            let e = still ? 9 : (frozen ?? context.date.timeIntervalSince(start))
            content(e)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NirColor.pine.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("app.name"))
    }

    private func content(_ e: Double) -> some View {
        let enter = ease(e / 0.38)                       // the mascot arrives
        let word = ease((e - 0.55) / 0.4)                // the wordmark
        let move = !reduceMotion
        return VStack(spacing: 4) {
            NirmayaMascotView(size: 104, engine: engine) { signal(Date().timeIntervalSince(start), e) }
                .scaleEffect(move ? 0.86 + 0.14 * enter : 1)
                .opacity(enter)
            Text("app.name")
                .font(.display(48, relativeTo: .largeTitle))
                .tracking(-48 * 0.02)
                .foregroundStyle(NirColor.stageInk)
                .opacity(word)
                .offset(y: move ? 10 * (1 - word) : 0)
        }
        .offset(y: -18)
    }

    /// 0 to 1, ease-out, clamped.
    private func ease(_ x: Double) -> Double { let c = min(max(x, 0), 1); return 1 - pow(1 - c, 3) }

    /// What the mascot does and when: eyes open (connecting), the ring swings round (thinking), a hello hop (speaking), then rest.
    private func signal(_ live: Double, _ frozenAt: Double) -> OrbSignal {
        let e = frozen != nil || still ? frozenAt : live
        if reduceMotion || still { return OrbSignal(state: .idle) }
        if e < 0.22 { return OrbSignal(state: .connecting) }
        if e < 0.72 { return OrbSignal(state: .thinking) }
        if e < 0.95 { return OrbSignal(state: .speaking, agentLevel: 0.95) }
        return OrbSignal(state: .idle)
    }
}
