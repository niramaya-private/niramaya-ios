import SwiftUI

/// The mascot at a small size, with its own engine. For buttons, rows and headers.
struct MascotBadge: View {
    var size: CGFloat = 26
    var state: OrbState = .idle
    var needsYou = false
    @State private var engine = NirmayaMascotEngine()

    var body: some View {
        NirmayaMascotView(size: size, engine: engine) { OrbSignal(state: state, needsYou: needsYou) }
            .frame(width: size * 1.15, height: size * 1.15)
            .accessibilityHidden(true)
    }
}
