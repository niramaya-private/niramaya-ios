import SwiftUI

/// The first moment of the app. The first frame is the static launch screen (the same pine ground and the same leaf mark,
/// from `LaunchMark`, centred), so nothing jumps. Then one soft pulse leaves the mark and the wordmark settles in under it.
/// Under 1.2 s. Reduce Motion keeps only the wordmark fade. `still` draws the finished frame without any motion: it is what the
/// app shows if the saved session is still being checked when the splash ends, so the hand over is seamless.
struct SplashView: View {
    /// Draw the finished frame and stop.
    var still = false
    /// Time the splash is held at least. The caller removes the view after this.
    static let length = 1.1
    /// The mark is drawn at this size on the launch screen and here.
    static let markSize: CGFloat = 120

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            Color("LaunchPine").ignoresSafeArea()
            if !reduceMotion && !still {
                Circle().strokeBorder(NirColor.glow.opacity(pulse ? 0 : 0.45), lineWidth: 2)
                    .frame(width: Self.markSize * 0.9, height: Self.markSize * 0.9)
                    .scaleEffect(pulse ? 2.1 : 0.9)
                    .accessibilityHidden(true)
            }
            Image("LaunchMark").resizable().scaledToFit().frame(width: Self.markSize, height: Self.markSize).accessibilityHidden(true)
            Text(verbatim: "Niramaya")
                .font(.nirFixed(.brand, size: 30)).tracking(-0.3)
                .foregroundStyle(NirColor.stageInk)
                .offset(y: Self.markSize / 2 + 44 + (still || shown ? 0 : 8))
                .opacity(still || shown ? 1 : 0)
                .accessibilityLabel(Text(verbatim: "Niramaya"))
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .onAppear {
            guard !still, !shown else { return }
            withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.45).delay(reduceMotion ? 0 : 0.2)) { shown = true }
            if !reduceMotion { withAnimation(.easeOut(duration: 0.9)) { pulse = true } }
        }
    }
}
