import SwiftUI

/// The first moment of the app: the brand mark on deep pine, fading in once, nothing else. It continues the static launch
/// screen (same pine), so there is no white flash. `still` draws the finished frame without any motion: it is what the app
/// shows if the saved session is still being checked when the fade ends, so the hand over is seamless.
struct SplashView: View {
    /// Draw the finished frame and stop.
    var still = false
    /// Time the splash is held at least. The caller removes the view after this.
    static let length = 1.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        NirBrandMark(size: 44, onDark: true)
            .opacity(still || shown ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(NirColor.pine.ignoresSafeArea())
            .environment(\.colorScheme, .dark)
            .onAppear {
                guard !still, !shown else { return }
                // A fade, 0.25 s ease out. Under Reduce Motion it is the same fade without a delay (a fade is allowed).
                withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.25)) { shown = true }
            }
    }
}
