import SwiftUI

/// Four cards fanned like a hand, on the sign-in page. Each card lights as the form is filled in and
/// the fan lifts with a tick when sign in is done. Cards: pink, green, blue and a plain one.
struct CareFan: View {
    var progress: Int = 0
    var done = false
    var width: CGFloat = 240
    var shake: Int = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dealt = false

    static let lift = Animation.spring(response: 0.42, dampingFraction: 1)
    static let stage = CGSize(width: 460, height: 348)
    static let card = CGSize(width: 220, height: 136)

    struct Spec {
        let fill: Color
        let symbol: String
        let x: CGFloat
        let y: CGFloat
        let angle: Double
    }

    static let cards: [Spec] = [
        Spec(fill: NirColor.surface, symbol: "heart.text.square", x: 18, y: 176, angle: -16),
        Spec(fill: NirColor.green, symbol: "pills.fill", x: 78, y: 132, angle: -6),
        Spec(fill: NirColor.blue, symbol: "testtube.2", x: 138, y: 88, angle: 5),
        Spec(fill: NirColor.pink, symbol: "stethoscope", x: 198, y: 44, angle: 15),
    ]

    private var scale: CGFloat { width / Self.stage.width }

    var body: some View {
        ZStack {
            ForEach(Array(Self.cards.enumerated()), id: \.offset) { i, spec in
                card(i, spec)
            }
            CareFanTick(done: done, still: reduceMotion)
                .position(x: 250, y: 146)
        }
        .frame(width: Self.stage.width, height: Self.stage.height)
        .scaleEffect(scale)
        .frame(width: Self.stage.width * scale, height: Self.stage.height * scale)
        .keyframeAnimator(initialValue: CGFloat(0), trigger: shake) { content, x in
            content.offset(x: x)
        } keyframes: { _ in
            let a: CGFloat = reduceMotion ? 0 : 1
            LinearKeyframe(-12 * a, duration: 0.07)
            LinearKeyframe(10 * a, duration: 0.09)
            LinearKeyframe(-6 * a, duration: 0.08)
            LinearKeyframe(3 * a, duration: 0.07)
            LinearKeyframe(0, duration: 0.09)
        }
        .onAppear { dealt = true }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text("login.fan.a11y"))
        .accessibilityValue(Text(done ? L.t("login.fan.done") : L.t("login.fan.steps", min(progress, 4))))
    }

    private func card(_ i: Int, _ spec: Spec) -> some View {
        let lit = done || progress > i
        let deal = reduceMotion || dealt ? CGFloat(1) : CGFloat(0)
        let lift: CGFloat = reduceMotion ? 0 : (done ? -22 : (lit ? -14 : 0))
        let grow: CGFloat = reduceMotion ? 1 : (done ? 1.04 : (lit ? 1.03 : 1))
        return CareFanCard(spec: spec, lit: lit)
            .scaleEffect(grow)
            .offset(y: lift)
            .animation(reduceMotion ? .easeOut(duration: 0.15) : Self.lift.delay(done ? Double(i) * 0.045 : 0), value: lift)
            .rotationEffect(.degrees(spec.angle + 18 * (1 - deal)))
            .scaleEffect(0.88 + 0.12 * deal)
            .offset(x: 70 * (1 - deal), y: -150 * (1 - deal))
            .opacity(deal)
            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.25).delay(Double(i) * 0.05 + 0.12), value: dealt)
            .position(x: spec.x + Self.card.width / 2, y: spec.y + Self.card.height / 2 - 4)
    }
}

private struct CareFanCard: View {
    let spec: CareFan.Spec
    let lit: Bool

    private let ink = NirColor.onField

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous).fill(spec.fill)
            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(NirColor.ink.opacity(spec.fill == NirColor.surface ? 0.9 : 0), lineWidth: 1.5)
            Image(systemName: spec.symbol)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(ink)
                .offset(x: 20, y: 26)
            ForEach(0..<4, id: \.self) { d in
                Circle().fill(ink)
                    .frame(width: 7.2, height: 7.2)
                    .offset(x: 24 + CGFloat(d) * 16 - 3.6, y: 112 - 3.6)
            }
            .opacity(lit ? 0.9 : 0.5)
            ZStack {
                Circle().fill(ink).opacity(lit ? 1 : 0)
                Circle().stroke(ink, lineWidth: 2.2)
                Path { p in
                    p.move(to: CGPoint(x: 6, y: 12.5))
                    p.addLine(to: CGPoint(x: 10.2, y: 16.7))
                    p.addLine(to: CGPoint(x: 17.8, y: 8.1))
                }
                .stroke(NirColor.background, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                .opacity(lit ? 1 : 0)
            }
            .frame(width: 24, height: 24)
            .offset(x: 190 - 12, y: 112 - 12)
        }
        .frame(width: CareFan.card.width, height: CareFan.card.height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.25), value: lit)
    }
}

private struct CareFanTick: View {
    let done: Bool
    let still: Bool
    @State private var shown = false
    @State private var drawn: CGFloat = 0

    var body: some View {
        ZStack {
            Circle().fill(NirColor.onField)
            CareFanCheck()
                .trim(from: 0, to: drawn)
                .stroke(Color(hex: 0xFAF5F2), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 80, height: 80)
        .opacity(shown ? 1 : 0)
        .animation(still ? .easeOut(duration: 0.15) : .easeOut(duration: 0.16).delay(0.1), value: shown)
        .scaleEffect(shown || still ? 1 : 0.6)
        .onAppear { if done { shown = true; drawn = 1 } }
        .onChange(of: done) { _, now in
            if !now {
                var reset = SwiftUI.Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) { shown = false; drawn = 0 }
                return
            }
            if still {
                withAnimation(.easeOut(duration: 0.15)) { shown = true; drawn = 1 }
                return
            }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.64).delay(0.1)) { shown = true }
            withAnimation(.easeOut(duration: 0.28).delay(0.22)) { drawn = 1 }
        }
        .accessibilityHidden(true)
    }
}

private struct CareFanCheck: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let ox = rect.midX - 250, oy = rect.midY - 150
        p.move(to: CGPoint(x: 233 + ox, y: 151 + oy))
        p.addLine(to: CGPoint(x: 245 + ox, y: 163 + oy))
        p.addLine(to: CGPoint(x: 269 + ox, y: 136 + oy))
        return p
    }
}
