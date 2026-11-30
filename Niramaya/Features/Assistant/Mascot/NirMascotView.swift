import SwiftUI

/// The Nirmaya assistant's mascot: a soft pine body, a saffron ring orbiting it and eyes that carry the expression.
///
/// One `TimelineView` (60 fps while it moves, 30 fps when calm, stopped while the app is not active or the mascot is covered) steps `NirMascotEngine` and one `Canvas` draws the frame
/// (`NirMascotDrawing`). Colours come from the design tokens (`NirMascotLook`). A finger on the mascot makes it
/// look at the finger; a tap pokes it (quick pokes escalate, with haptics to match).
/// Decorative for accessibility: the assistant's status line carries the meaning.
struct NirMascotView: View {
    /// The layout is `size * 1.72` square; the halo, ring and effects may draw past it.
    var size: CGFloat = 176
    var input: () -> NirMascotInput
    /// True while something is drawn over the mascot (the chat sheet): nothing is stepped or drawn then.
    var covered = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    /// 60 fps while it moves, 30 fps while it is calm (idle or asleep). Re-read twice a second, and raised at once by a finger.
    @State private var fullRate = true
    @Environment(\.colorScheme) private var colorScheme
    @State private var ownEngine = NirMascotEngine()
    private let sharedEngine: NirMascotEngine?
    @State private var touchStart: CGPoint?
    @State private var touchMoved = false

    private var engine: NirMascotEngine { sharedEngine ?? ownEngine }

    /// Driven by the assistant, optionally with an engine the caller can nudge (typing, sending).
    init(size: CGFloat = 176, engine: NirMascotEngine? = nil, covered: Bool = false, input: @escaping () -> NirMascotInput) {
        self.size = size
        self.covered = covered
        self.input = input
        sharedEngine = engine
    }

    var body: some View {
        let side = size * 1.72
        Group {
            if reduceMotion {
                TimelineView(.periodic(from: .now, by: 0.25)) { context in canvas(date: context.date) }
            } else {
                TimelineView(.animation(minimumInterval: fullRate ? 1.0 / 60.0 : 1.0 / 30.0, paused: covered || scenePhase != .active)) { context in canvas(date: context.date) }
            }
        }
        .task {
            while !Task.isCancelled {
                let want = !engine.calm
                if want != fullRate { fullRate = want }
                try? await Task.sleep(for: .milliseconds(400))
            }
        }
        .frame(width: side, height: side)
        .contentShape(Circle())
        .gesture(touch(side: side))
        .accessibilityHidden(true)
    }

    private func canvas(date: Date) -> some View {
        let frame = engine.step(now: date.timeIntervalSinceReferenceDate, input: input(), reduceMotion: reduceMotion)
        let R = NirMascotGeometry.radius(size: Double(size))
        let canvasSide = size * 2.7
        let light = colorScheme == .light
        let look = NirMascotLook.forScheme(light: light)
        return Canvas(rendersAsynchronously: false) { context, canvasSize in
            NirMascotDrawing.lightStage = light
            NirMascotDrawing.draw(frame, R: R, look: look, in: &context, size: canvasSize)
        } symbols: {
            // Text is laid out once here, not once per frame inside the renderer (that was most of the cost while asleep).
            Text("z").font(.system(size: NirMascotDrawing.glyphSize, weight: .heavy)).foregroundStyle(NirMascotDrawing.markColorFor(light: light)).tag(NirMascotDrawing.Glyph.z)
            Text("?").font(.system(size: NirMascotDrawing.glyphSize, weight: .heavy)).foregroundStyle(NirMascotDrawing.markColorFor(light: light)).tag(NirMascotDrawing.Glyph.question)
            Text("2").font(.system(size: NirMascotDrawing.glyphSize, weight: .bold)).foregroundStyle(.white).tag(NirMascotDrawing.Glyph.two)
        }
        .frame(width: canvasSide, height: canvasSide)
        .frame(width: size * 1.72, height: size * 1.72)
        .allowsHitTesting(false)
    }

    /// Dragging moves the gaze; a tap pokes it.
    private func touch(side: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if touchStart == nil { touchStart = value.startLocation; touchMoved = false }
                if !fullRate { fullRate = true }
                if hypot(value.translation.width, value.translation.height) > 10 { touchMoved = true }
                engine.look(x: Double((value.location.x - side / 2) / (side * 0.35)),
                            y: Double((value.location.y - side / 2) / (side * 0.35)))
            }
            .onEnded { _ in
                if !touchMoved { NirMascotHaptics.poke(engine.poke()) }
                touchStart = nil
                touchMoved = false
            }
    }
}

/// The mascot's colours: body gradient stops, eye colour, ring colour. Pine and mint with the saffron ring, light and dark.
struct NirMascotLook: Equatable {
    var bodyStops: [Color]
    var eyes: Color
    var ring: Color

    static func forScheme(light: Bool) -> NirMascotLook {
        light
        ? NirMascotLook(bodyStops: [Color(mascotHex: 0x0A453B), Color(mascotHex: 0x13745F), Color(mascotHex: 0x4DB896)],
                        eyes: Color(mascotHex: 0xF4FBF7), ring: Color(mascotHex: 0xD4921F))
        : NirMascotLook(bodyStops: [Color(mascotHex: 0x14705F), Color(mascotHex: 0x2FA58B), Color(mascotHex: 0x8EE3C6)],
                        eyes: Color(mascotHex: 0x06231E), ring: Color(mascotHex: 0xE8B04A))
    }
}

// MARK: - Drawing

/// Draws one `NirMascotFrame`: the showcase's `draw()`, `drawCore()`, `earsSVG()`, `eye()`,
/// `charSVG()` and `blastSVG()`.
enum NirMascotDrawing {
    /// Set for each frame from the colour scheme: on a light background the cream ring and white
    /// marks would vanish, so they turn deep slate (the showcase's light palette).
    static var lightStage = false
    static var haloColor: Color { lightStage ? Color(mascotHex: 0x13745F) : Color(mascotHex: 0x58D3AE) }
    static let blushColor = Color(mascotHex: 0xFF8FA3)
    static var markColor: Color { markColorFor(light: lightStage) }
    static func markColorFor(light: Bool) -> Color { light ? Color(mascotHex: 0x0E1A17) : Color(mascotHex: 0xEAF2EE) }

    /// Letters are Canvas symbols: laid out once at `glyphSize`, then drawn scaled and faded with the context.
    enum Glyph: Hashable { case z, question, two }
    static let glyphSize: CGFloat = 100
    /// Draws a symbol letter whose bottom leading (or centre) corner sits at `p`, scaled from `glyphSize` to `fontSize`.
    private static func drawGlyph(_ g: Glyph, in stage: GraphicsContext, at p: CGPoint, fontSize: Double, opacity: Double, anchor: UnitPoint) {
        guard let sym = stage.resolveSymbol(id: g) else { return }
        var c = stage
        c.opacity = stage.opacity * opacity
        c.translateBy(x: p.x, y: p.y)
        c.scaleBy(x: fontSize / Double(glyphSize), y: fontSize / Double(glyphSize))
        c.draw(sym, at: .zero, anchor: anchor)
    }
    static let pingBlue = Color(mascotHex: 0xE8B04A)
    static let bubbleBlue = Color(mascotHex: 0x0D6354)
    static let mouthColor = Color(mascotHex: 0x06231E)
    static var smokeColor: Color { lightStage ? Color(mascotHex: 0x7C8B85) : Color(mascotHex: 0xB5C4BD) }

    static func draw(_ f: NirMascotFrame, R: Double, look: NirMascotLook, in context: inout GraphicsContext, size: CGSize) {
        let c = NirMascotGeometry.center(in: size, frame: f, R: R)
        let u = NirMascotGeometry.px(R)
        let t = f.t
        let eyes = NirMascotGeometry.eyes(center: c, R: R, frame: f)
        let pivot = CGPoint(x: c.x, y: c.y + R)

        // Everything shakes and swells together during the blast.
        var stage = context
        if f.shakeX != 0 || f.shakeY != 0 { stage.translateBy(x: f.shakeX * R, y: f.shakeY * R) }
        if f.swell > 0 {
            let sw = 1 + f.swell * 0.04
            stage.concatenate(CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: sw, y: sw).translatedBy(x: -c.x, y: -c.y))
        }

        // Soft halo so the body reads on black .
        do {
            let haloR = R * 2.1 + f.listen * R * 0.5
            stage.fill(circle(c, haloR), with: .radialGradient(Gradient(colors: [haloColor.opacity(0.12), haloColor.opacity(0)]),
                                                             center: c, startRadius: 0, endRadius: haloR))
        }

        let tilt = rotation(f.tilt, about: pivot)
        let bodyPts = NirMascotGeometry.bodyPoints(center: c, R: R, squash: f.squash, t: t)
        let body = smoothPath(bodyPts)
        let gradientAngle = NirMascotGeometry.gradientAngle(t: t, gazeX: f.gazeX)
        func bodyShading(in box: CGRect) -> GraphicsContext.Shading {
            if look.bodyStops.count < 2 { return .color(look.bodyStops.first ?? .gray) }
            let g = NirMascotGeometry.gradientPoints(angle: gradientAngle, in: box)
            return .linearGradient(Gradient(colors: look.bodyStops), startPoint: g.start, endPoint: g.end)
        }

        // Ears, behind the body so their roots tuck under the head.
        if f.ears > 0.01 { drawEars(f, center: c, R: R, tilt: tilt, look: look, shading: bodyShading, in: &stage) }


        // Body, eyes and blush tilt together about the bottom of the body.
        var bodyCtx = stage
        bodyCtx.concatenate(tilt)
        bodyCtx.fill(body, with: bodyShading(in: boundingBox(bodyPts)))
        if f.char > 0.01 { drawChar(f, body: body, center: c, R: R, in: bodyCtx) }

        // The face () is drawn tilted and clipped to the body.
        drawFace(f, eyes: eyes, center: c, R: R, look: look, tilt: tilt, in: stage) { _ in }
        if f.blush > 0.01 {
            for side in [-1.0, 1.0] {
                let bx = (eyes.left.x + eyes.right.x) / 2 + side * eyes.spacing * 1.25
                let by = eyes.left.y + eyes.height * 0.75
                let rx = eyes.width * 0.9, ry = eyes.width * 0.4
                bodyCtx.fill(Path(ellipseIn: CGRect(x: bx - rx, y: by - ry, width: rx * 2, height: ry * 2)),
                             with: .color(blushColor.opacity(0.55 * f.blush)))
            }
        }

        // The ring(s), passing behind the body and in front of it. Saffron while it needs you
        // (flashing on each ping), red-tinged when angry, scorched grey after the blast.
        let needMix = min(max(f.needA * 0.55 + f.needA * (1 - f.ping) * 0.45, 0), 1)
        var ringColor = look.ring
        if needMix > 0.001 { ringColor = ringColor.mix(with: pingBlue, by: needMix, in: .device) }
        if f.angry > 0.001 { ringColor = ringColor.mix(with: Color(mascotHex: 0xC9524A), by: f.angry * 0.45, in: .device) }
        if f.char > 0.001 { ringColor = ringColor.mix(with: Color(mascotHex: 0x3D3936), by: f.char * 0.85, in: .device) }
        for i in 0..<NirMascotGeometry.ringCount(f) {
            let ring = NirMascotGeometry.ring(i, center: c, R: R, frame: f)
            drawRing(ring, index: i, color: ringColor, frame: f, R: R, center: c, in: &stage)
        }

        // Error: a little question mark.
        if f.question > 0.01 {
            let fs = R * 0.45
            drawGlyph(.question, in: stage, at: CGPoint(x: c.x + R * 0.95, y: c.y - R * 0.8 + fs * 0.22), fontSize: fs,
                      opacity: (0.6 + 0.4 * sin(t * 3)) * f.question, anchor: .bottomLeading)
        }

        // Asleep: soft puffs of breath drift up and fade, and z's.
        for pf in f.puffs {
            let p = pf.age / 3.6
            let x = c.x + R * (0.55 + pf.x) + p * R * 0.5, y = c.y - R * 0.55 - p * R * 1.3
            let r = R * (0.07 + p * 0.22) * pf.s
            let op = sin(min(1, p * 1.4) * .pi) * 0.55 * f.sleepZs
            for (dx, dy, k) in [(0.0, 0.0, 1.0), (-0.55, 0.25, 0.7), (0.5, 0.3, 0.6)] {
                softPuff(at: CGPoint(x: x + r * dx, y: y + r * dy), radius: r * k, color: smokeColor, opacity: op,
                         stops: [0.9, 0.45, 0], in: &stage)
            }
        }
        if f.sleepZs > 0.01 {
            for z in NirMascotGeometry.sleepZs(center: c, R: R, t: t) {
                drawGlyph(.z, in: stage, at: CGPoint(x: z.origin.x, y: z.origin.y + z.size * 0.22), fontSize: z.size,
                          opacity: z.opacity * f.sleepZs, anchor: .bottomLeading)
            }
        }

        // Poke sparkles.
        for s in f.sparks {
            let d = R * 1.1 + s.distance * NirMascotGeometry.phoneScale * u
            let r = R * 0.05 * s.life
            stage.fill(circle(CGPoint(x: c.x + cos(s.angle) * d, y: c.y + sin(s.angle) * d), r), with: .color(.white.opacity(s.life)))
        }

        if f.needA > 0.02 { drawBubble(f, center: c, R: R, in: stage) }
        if f.micOff > 0.02 { drawMicBadge(f, center: c, R: R, in: stage) }
        if !f.steam.isEmpty { drawSteam(f, center: c, R: R, in: &stage) }


        if let bt = f.blast, !f.reduced { drawBlast(f, bt: bt, center: c, R: R, canvas: size, in: &context) }
    }

    // MARK: Ears

    /// The showcase's `earsSVG`: two rounded ears in the body's colours with a lighter inner ear.
    private static func drawEars(_ f: NirMascotFrame, center c: CGPoint, R: Double, tilt: CGAffineTransform, look: NirMascotLook,
                                 shading: (CGRect) -> GraphicsContext.Shading, in ctx: inout GraphicsContext) {
        let k = max(0, f.ears)
        let top = c.y - R * 0.9 * (1 - f.squash)
        let len = R * 0.48 * k, wid = R * 0.22
        for side in [-1.0, 1.0] {
            var ear = ctx
            ear.concatenate(tilt)
            ear.translateBy(x: c.x + side * R * 0.5, y: top + R * 0.2)
            ear.rotate(by: .degrees(side < 0 ? f.earAngleLeft : f.earAngleRight))
            var outer = Path()
            outer.move(to: CGPoint(x: -wid, y: 0))
            outer.addCurve(to: CGPoint(x: 0, y: -len), control1: CGPoint(x: -wid, y: -len * 0.7), control2: CGPoint(x: -wid * 0.4, y: -len))
            outer.addCurve(to: CGPoint(x: wid, y: 0), control1: CGPoint(x: wid * 0.4, y: -len), control2: CGPoint(x: wid, y: -len * 0.7))
            outer.closeSubpath()
            ear.fill(outer, with: shading(CGRect(x: -wid, y: -len, width: wid * 2, height: max(len, 0.01))))
            var inner = Path()
            inner.move(to: CGPoint(x: -wid * 0.5, y: -len * 0.1))
            inner.addCurve(to: CGPoint(x: 0, y: -len * 0.8), control1: CGPoint(x: -wid * 0.5, y: -len * 0.6), control2: CGPoint(x: -wid * 0.2, y: -len * 0.8))
            inner.addCurve(to: CGPoint(x: wid * 0.5, y: -len * 0.1), control1: CGPoint(x: wid * 0.2, y: -len * 0.8), control2: CGPoint(x: wid * 0.5, y: -len * 0.6))
            inner.closeSubpath()
            ear.fill(inner, with: .color(look.eyes.opacity(0.35)))
        }
    }

    // MARK: Face

    /// Eyes, brows and mouths, clipped to the body and tilted with it.
    private static func drawFace(_ f: NirMascotFrame, eyes: NirMascotGeometry.Eyes, center c: CGPoint, R: Double,
                                 look: NirMascotLook, tilt: CGAffineTransform, in stage: GraphicsContext,
                                 underEyes: (inout GraphicsContext) -> Void) {
        let t = f.t
        var face = stage
        face.clip(to: smoothPath(NirMascotGeometry.bodyPoints(center: c, R: R * 0.97, squash: f.squash, t: t)).applying(tilt))
        face.concatenate(tilt)
        let an = f.angry
        let eyeMidX = (eyes.left.x + eyes.right.x) / 2, eyeY = eyes.left.y
        let ex = eyeMidX - c.x

        // Angry: a faint warm flush over the body and a soft red glow behind the eyes.
        if an > 0.02 {
            face.fill(Path(CGRect(x: c.x - R * 1.3, y: c.y - R * 1.3, width: R * 2.6, height: R * 2.6)),
                      with: .color(Color(mascotHex: 0xB8452F).opacity(0.07 * an)))
            let red = Color(mascotHex: 0xFF3B3B)
            for p in [eyes.left, eyes.right] {
                let r = eyes.width * 2.2
                face.fill(circle(p, r), with: .radialGradient(Gradient(colors: [red.opacity(0.35 * an), red.opacity(0)]),
                                                           center: p, startRadius: 0, endRadius: r))
            }
        }

        underEyes(&face)

        let eyeColor: Color = f.char > 0.3 ? Color(mascotHex: 0xFBF7EE)
            : an > 0.01 ? look.eyes.mix(with: Color(mascotHex: 0xFF4040), by: an, in: .device) : look.eyes
        let jit = an * R * 0.012
        // An expression change cross-fades the old eye shape into the new one (under a blink).
        let fading = f.expressionMix < 1 && f.previousExpression != f.expression
        for (expr, weight) in fading ? [(f.previousExpression, 1 - f.expressionMix), (f.expression, f.expressionMix)] : [(f.expression, 1.0)] {
            var ctx = face
            ctx.opacity = f.eyeOpacity * weight
            for (side, p, fore) in [(-1.0, eyes.left, eyes.foreLeft), (1.0, eyes.right, eyes.foreRight)] {
                let q = CGPoint(x: p.x + sin(t * 53 + side) * jit, y: p.y + cos(t * 47 + side) * jit)
                drawEye(expr, side: side, at: q, w: eyes.width, h: eyes.height, fore: fore, blink: f.blink,
                        lean: eyes.lean, t: t, color: eyeColor, in: &ctx)
            }
        }

        // Angry brows: sharp, inner ends down.
        if an > 0.02 {
            for (side, p) in [(-1.0, eyes.left), (1.0, eyes.right)] {
                let by = eyeY - eyes.height * 0.7, bw = eyes.width * 1.35
                var brow = Path()
                brow.move(to: CGPoint(x: p.x + side * bw, y: by - R * 0.05))
                brow.addLine(to: CGPoint(x: p.x - side * bw * 0.9, y: by + R * 0.05))
                face.stroke(brow, with: .color(Color(mascotHex: 0x2A0D10).opacity(an)),
                            style: StrokeStyle(lineWidth: R * 0.06, lineCap: .round))
            }
        }

        // Raised soft brows: listening carefully (lifting as you speak up), or wanting your attention.
        let browA = max(f.focus, f.needA)
        if browA > 0.02, ![.happy, .laughing, .sleepy, .wink, .angry, .dizzy].contains(f.expression) {
            let lift = R * (0.05 + 0.06 * f.listen + 0.04 * f.needA * (1 + f.needGlance))
            let bw = eyes.width * 1.25
            for (side, p) in [(-1.0, eyes.left), (1.0, eyes.right)] {
                let by = eyeY - eyes.height * 0.62 - lift, inner = -side
                var brow = Path()
                brow.move(to: CGPoint(x: p.x - bw, y: by + (inner < 0 ? -R * 0.025 : R * 0.02)))
                brow.addQuadCurve(to: CGPoint(x: p.x + bw, y: by + (inner > 0 ? -R * 0.025 : R * 0.02)),
                                  control: CGPoint(x: p.x, y: by - R * 0.035))
                face.stroke(brow, with: .color(look.eyes.opacity(0.9 * browA)),
                            style: StrokeStyle(lineWidth: R * 0.045, lineCap: .round))
            }
        }

        // Laughing: a wide open "D" mouth with a little tongue, chuckling open and shut.
        if f.laugh > 0.02 {
            let la = f.laugh, ch = 0.7 + 0.3 * abs(sin(t * 9.5))
            let mw = R * 0.17 * (0.6 + 0.4 * la), mh = R * 0.17 * la * ch
            let mx = c.x + ex * 0.6, my = eyeY + R * 0.34
            var mouth = Path()
            mouth.move(to: CGPoint(x: mx - mw, y: my))
            mouth.addQuadCurve(to: CGPoint(x: mx + mw, y: my), control: CGPoint(x: mx, y: my - R * 0.02))
            mouth.addCurve(to: CGPoint(x: mx - mw, y: my), control1: CGPoint(x: mx + mw, y: my + mh * 1.1), control2: CGPoint(x: mx - mw, y: my + mh * 1.1))
            mouth.closeSubpath()
            var m = face
            m.opacity = min(1, la * 1.5)
            m.fill(mouth, with: .color(mouthColor))
            m.clip(to: mouth)
            let trx = mw * 0.55, tr = mh * 0.42
            m.fill(Path(ellipseIn: CGRect(x: mx - trx, y: my + mh * 0.95 - tr, width: trx * 2, height: tr * 2)), with: .color(blushColor))
        }

        // The yawn: a small dark mouth opens below the eyes and closes again.
        if f.yawn > 0.02 {
            let rx = R * 0.1 * (0.6 + 0.4 * f.yawn), ry = R * 0.15 * f.yawn
            let p = CGPoint(x: c.x + ex * 0.6, y: eyeY + R * 0.44)
            face.fill(Path(ellipseIn: CGRect(x: p.x - rx, y: p.y - ry, width: rx * 2, height: ry * 2)),
                      with: .color(mouthColor.opacity(0.85 * min(1, f.yawn * 2))))
        }
    }

    // MARK: Burned

    /// Charcoal all over: a dark gradient, a sooty speckle, a faint sheen and embers cooling on the edges.
    private static func drawChar(_ f: NirMascotFrame, body: Path, center c: CGPoint, R: Double, in bodyCtx: GraphicsContext) {
        var ctx = bodyCtx
        ctx.opacity = f.char
        let hot = CGPoint(x: c.x - R * 0.25, y: c.y - R * 0.3)
        ctx.fill(body, with: .radialGradient(Gradient(stops: [
            .init(color: Color(mascotHex: 0x3A3532), location: 0),
            .init(color: Color(mascotHex: 0x1D1A18), location: 0.6),
            .init(color: Color(mascotHex: 0x0B0A09), location: 1),
        ]), center: hot, startRadius: 0, endRadius: R * 1.4))
        var soot = ctx
        soot.clip(to: body)
        let place = CGAffineTransform(translationX: c.x, y: c.y).scaledBy(x: R, y: R)
        soot.fill(Speckle.paths.dark.applying(place), with: .color(.black.opacity(0.42)))
        soot.fill(Speckle.paths.light.applying(place), with: .color(Color(mascotHex: 0x6B625C).opacity(0.3)))
        let sheen = CGRect(x: c.x - R * 0.65, y: c.y - R * 0.62, width: R * 0.6, height: R * 0.24)
        soot.fill(Path(ellipseIn: sheen), with: .radialGradient(Gradient(colors: [.white.opacity(0.06), .white.opacity(0)]),
                                                               center: CGPoint(x: sheen.midX, y: sheen.midY), startRadius: 0, endRadius: R * 0.3))
        let ember = NirBlast.ember(f.blast ?? 99)
        if ember > 0.01 {
            ctx.fill(body, with: .radialGradient(Gradient(stops: [
                .init(color: Color(mascotHex: 0xFF6A1A).opacity(0), location: 0.72),
                .init(color: Color(mascotHex: 0xFF7A1F).opacity(0.75 * ember), location: 0.92),
                .init(color: Color(mascotHex: 0xFFB347).opacity(0.9 * ember), location: 1),
            ]), center: c, startRadius: 0, endRadius: R * 1.05))
        }
    }

    /// A fixed soot texture in body radii (dots across -1.2...1.2), built once.
    private enum Speckle {
        static let paths: (dark: Path, light: Path) = {
            var rng = NirMascotRandom(seed: 4)
            var dark = Path(), light = Path()
            for i in 0..<420 {
                let x = rng.range(-1.2, 1.2), y = rng.range(-1.2, 1.2)
                let r = rng.range(0.006, i % 5 == 0 ? 0.03 : 0.014)
                let rect = CGRect(x: x - r, y: y - r * rng.range(0.6, 1), width: r * 2, height: r * 2 * rng.range(0.6, 1))
                if i % 3 == 0 { light.addEllipse(in: rect) } else { dark.addEllipse(in: rect) }
            }
            return (dark, light)
        }()
    }

    // MARK: Needs you

    /// A blue notification bubble with a bell and a count above the right shoulder, joined by two
    /// thought dots; it pops in with a bounce, bobs, and the bell wiggles on each ping.
    private static func drawBubble(_ f: NirMascotFrame, center c: CGPoint, R: Double, in stage: GraphicsContext) {
        let k = f.needA, t = f.t
        let pop = k < 1 ? 1 - pow(1 - k, 3) * cos(k * 7) : 1
        let bob = sin(t * 2.2) * R * 0.04
        let w = R * 0.78, h = R * 0.42
        let wig = f.ping < 1 ? sin(f.ping * .pi * 6) * 14 * (1 - f.ping) : 0
        var ctx = stage
        ctx.translateBy(x: c.x + R * 1.12, y: c.y - R * 1.12 + bob)
        ctx.scaleBy(x: max(pop, 0.001), y: max(pop, 0.001))
        ctx.opacity = min(1, k * 1.5)
        ctx.fill(circle(CGPoint(x: -w * 0.62, y: h * 0.78), R * 0.045), with: .color(pingBlue.opacity(0.8)))
        ctx.fill(circle(CGPoint(x: -w * 0.82, y: h * 1.08), R * 0.03), with: .color(pingBlue.opacity(0.6)))
        ctx.fill(Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: h / 2), with: .color(bubbleBlue))
        var bell = ctx
        bell.translateBy(x: -w * 0.2, y: 0)
        bell.concatenate(rotation(wig, about: CGPoint(x: 0, y: -h * 0.28)))
        var p = Path()
        p.move(to: CGPoint(x: -R * 0.085, y: R * 0.05))
        p.addCurve(to: CGPoint(x: 0, y: -R * 0.1), control1: CGPoint(x: -R * 0.085, y: -R * 0.02), control2: CGPoint(x: -R * 0.07, y: -R * 0.1))
        p.addCurve(to: CGPoint(x: R * 0.085, y: R * 0.05), control1: CGPoint(x: R * 0.07, y: -R * 0.1), control2: CGPoint(x: R * 0.085, y: -R * 0.02))
        p.addLine(to: CGPoint(x: R * 0.105, y: R * 0.075))
        p.addLine(to: CGPoint(x: -R * 0.105, y: R * 0.075))
        p.closeSubpath()
        bell.fill(p, with: .color(.white))
        bell.fill(circle(CGPoint(x: 0, y: R * 0.1), R * 0.025), with: .color(.white))
        drawGlyph(.two, in: ctx, at: CGPoint(x: w * 0.16, y: 0), fontSize: R * 0.2, opacity: 1, anchor: .center)
    }

    // MARK: Mic unavailable

    /// A small grey "mic off" badge beside the mascot's shoulder; it glances at it now and then.
    private static func drawMicBadge(_ f: NirMascotFrame, center c: CGPoint, R: Double, in stage: GraphicsContext) {
        let k = f.micOff
        let pop = k < 1 ? 1 - pow(1 - k, 3) * cos(k * 7) : 1
        var ctx = stage
        ctx.translateBy(x: c.x + R * 1.05, y: c.y - R * 0.95 + sin(f.t * 2) * R * 0.03)
        ctx.scaleBy(x: max(pop, 0.001), y: max(pop, 0.001))
        ctx.opacity = min(1, k * 1.5)
        let r = R * 0.24
        ctx.fill(circle(CGPoint(x: -r * 1.05, y: r * 1.15), R * 0.035), with: .color(Color(mascotHex: 0x8A97A6).opacity(0.8)))
        ctx.fill(circle(.zero, r), with: .color(Color(mascotHex: 0x56606D)))
        var icon = ctx.resolve(Image(systemName: "mic.slash.fill"))
        icon.shading = .color(.white)
        ctx.draw(icon, in: CGRect(x: -r * 0.5, y: -r * 0.5, width: r, height: r))
    }

    // MARK: Angry steam

    /// Soft, wispy pale steam from the top corners of the head, curling and fading as it rises.
    private static func drawSteam(_ f: NirMascotFrame, center c: CGPoint, R: Double, in stage: inout GraphicsContext) {
        stage.drawLayer { layer in
            layer.addFilter(.blur(radius: R * 0.035))
            for r in f.steam {
                let p = r.age / 1.6
                let sway = sin(r.age * 4 + r.x * 20) * R * 0.08 * p
                let x = c.x + r.side * R * (0.72 + p * 0.35 + r.x * 0.5) + sway, y = c.y - R * (0.85 + p)
                let rr = R * (0.06 + p * 0.2) * r.s
                let op = sin(min(1, p * 1.25) * .pi) * 0.38 * f.angry
                let col = Color(mascotHex: p < 0.3 ? 0xEFE3E0 : 0xD6D0CD)
                for (dx, dy, k) in [(0.0, 0.0, 1.0), (-0.6, 0.35, 0.7), (0.55, 0.3, 0.6)] {
                    softPuff(at: CGPoint(x: x + rr * dx, y: y + rr * dy), radius: rr * k * 1.25, color: col, opacity: op,
                             stops: [1, 0.7, 0], in: &layer)
                }
            }
        }
    }

    // MARK: Blast

    private static let blastColours = [0xFFD36B, 0xFF8A3D, 0xFF4A3D, 0xFFF3C4].map { Color(mascotHex: UInt32($0)) }

    /// The blast: heat glow, a white flash, a fireball wrapping him, a soft shockwave and sparks,
    /// thick smoke that engulfs him and clears, then smoke curling off the charcoal and ash drifting
    /// down, and the soot flakes he shakes off.
    private static func drawBlast(_ f: NirMascotFrame, bt: Double, center c: CGPoint, R: Double, canvas: CGSize,
                                  in context: inout GraphicsContext) {
        let t = f.t, e = bt - NirBlast.burst
        if bt < NirBlast.burst {
            let k = bt / NirBlast.burst
            let r = R * (1.2 + 0.3 * k)
            context.fill(circle(c, r), with: .radialGradient(Gradient(colors: [Color(mascotHex: 0xFF9A3D).opacity(0.5 * 0.8 * k),
                                                                              Color(mascotHex: 0xFF5A1F).opacity(0)]),
                                                            center: c, startRadius: 0, endRadius: r))
        }
        guard e >= 0 else { return }
        if e < 0.14 {
            context.fill(Path(CGRect(origin: .zero, size: canvas)), with: .color(Color(mascotHex: 0xFFF4D6).opacity(0.35 * (1 - e / 0.14))))
        }
        // Fire, shockwave and the thick smoke share one soft (blurred) layer.
        if e < 2.6 {
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: R * 0.06))
                if e < 0.6 {
                    let k = e / 0.6
                    var fire = layer
                    fire.opacity = 1 - k * k
                    let r = R * (1.1 + k * 1.1)
                    let fireStops = Gradient(stops: [
                        .init(color: Color(mascotHex: 0xFFFBE6), location: 0),
                        .init(color: Color(mascotHex: 0xFFE08A), location: 0.25),
                        .init(color: Color(mascotHex: 0xFF8A2A).opacity(0.9), location: 0.55),
                        .init(color: Color(mascotHex: 0xC2271F).opacity(0), location: 1),
                    ])
                    fire.fill(circle(c, r), with: .radialGradient(fireStops, center: c, startRadius: 0, endRadius: r))
                    // Billowing lobes so the fireball is not a perfect disc.
                    for i in 0..<7 {
                        let a = Double(i) / 7 * 2 * .pi + 0.4
                        let p = CGPoint(x: c.x + cos(a) * r * 0.42, y: c.y + sin(a) * r * 0.42 - k * R * 0.15)
                        let lr = r * (0.55 + 0.12 * sin(Double(i) * 2.3))
                        fire.fill(circle(p, lr), with: .radialGradient(fireStops, center: p, startRadius: 0, endRadius: lr))
                    }
                    var wave = layer
                    wave.opacity = 0.55 * (1 - k) * (1 - k)
                    wave.stroke(circle(c, R * (1.2 + k * 1.6)), with: .color(Color(mascotHex: 0xFFCF94)), lineWidth: max(R * 0.22 * (1 - k), 0.1))
                }
                if e > 0.15 {
                    let k = (e - 0.15) / 2.45
                    let fade = k < 0.2 ? k / 0.2 : max(0, 1 - (k - 0.2) / 0.8)
                    let smoke = Gradient(stops: [
                        .init(color: Color(mascotHex: 0x4B4845).opacity(0.95), location: 0),
                        .init(color: Color(mascotHex: 0x34322F).opacity(0.6), location: 0.6),
                        .init(color: Color(mascotHex: 0x262423).opacity(0), location: 1),
                    ])
                    var s = layer
                    s.opacity = fade * 0.95
                    for b in f.blastSmoke {
                        let d = R * (0.55 + b.v * (0.3 + 1.1 * k))
                        let p = CGPoint(x: c.x + cos(b.a) * d, y: c.y + sin(b.a) * d * 0.8 - k * R * 0.9)
                        let r = R * (0.45 + k * 0.35) * b.s
                        s.fill(circle(p, r), with: .radialGradient(smoke, center: p, startRadius: 0, endRadius: r))
                    }
                }
            }
        }
        if e < 1.3 {
            let k = e / 1.3
            for b in f.blastSparks {
                let d = R * (1 + b.v * 2.2 * (1 - pow(1 - k, 2.5)))
                let p = CGPoint(x: c.x + cos(b.a) * d, y: c.y + sin(b.a) * d + k * k * R * 0.9)
                context.fill(circle(p, R * 0.035 * b.s * (1 - k)), with: .color(blastColours[b.colour % 4].opacity(1 - k)))
            }
        }
        // Smoke rising off the burned body, and ash drifting down.
        if e > 1.2, f.char > 0.05 {
            for i in 0..<5 {
                let p = (t * 0.28 + Double(i) / 5).truncatingRemainder(dividingBy: 1)
                let x = c.x + R * (-0.6 + Double(i) * 0.3) + sin(p * 5 + Double(i) * 2) * R * 0.14
                let y = c.y - R * (0.8 + p * 1.3)
                softPuff(at: CGPoint(x: x, y: y), radius: R * (0.07 + p * 0.2) * 1.4, color: Color(mascotHex: 0x77716C),
                         opacity: sin(p * .pi) * 0.45 * f.char, stops: [1, 0.6, 0], in: &context)
            }
        }
        if e > 0.6, e < 5 {
            for i in 0..<8 {
                let p = (e * 0.22 + Double(i) / 8).truncatingRemainder(dividingBy: 1)
                let x = c.x + R * (-1.3 + Double(i) * 0.37) + sin(p * 5 + Double(i)) * R * 0.15
                let y = c.y - R * 1.4 + p * R * 2.9
                let rect = CGRect(x: x, y: y, width: R * 0.035, height: R * 0.022)
                let ash = Path(rect).applying(rotation(p * 400 + Double(i) * 50, about: CGPoint(x: x, y: y)))
                context.fill(ash, with: .color(Color(mascotHex: i % 3 != 0 ? 0x2E2A28 : 0xFF9A4A).opacity(sin(p * .pi) * 0.75)))
            }
        }
        for fl in f.flakes {
            context.fill(circle(CGPoint(x: c.x + fl.x * R, y: c.y + fl.y * R), fl.r * R), with: .color(Color(mascotHex: 0x1F1C1A).opacity(fl.life)))
        }
    }

    // MARK: Ring

    private static func drawRing(_ ring: NirRingGeometry, index: Int, color: Color, frame f: NirMascotFrame, R: Double,
                                 center c: CGPoint, in context: inout GraphicsContext) {
        context.drawLayer { layer in
            layer.opacity = ring.opacity
            let ellipse = ellipsePath(ring)
            let stroke = StrokeStyle(lineWidth: ring.lineWidth, lineCap: .round, lineJoin: .round)
            if ring.gap > 0.002 {
                // The dash: visible from `phase` for (1 - gap) of the way round.
                var start = ring.phase
                if start < 0 { start += 1 }
                let end = start + 1 - ring.gap
                var arc = ellipse.trimmedPath(from: start, to: min(end, 1))
                if end > 1 { arc.addPath(ellipse.trimmedPath(from: 0, to: end - 1)) }
                layer.stroke(arc, with: .color(color), style: stroke)
            } else {
                layer.stroke(ellipse, with: .color(color), style: stroke)
            }

            // The ping's ripple: a copy of the ring that grows and fades.
            if index == 0, f.needA > 0.05, f.ping < 1 {
                var ripple = ring
                ripple.rx *= 1 + f.ping * 0.45
                ripple.ry = max(abs(ring.ry), 0.5) * (1 + f.ping * 0.45)
                var r = layer
                r.opacity = (1 - f.ping) * 0.7 * f.needA
                r.stroke(ellipsePath(ripple), with: .color(pingBlue), lineWidth: max(R * 0.05 * (1 - f.ping), 0.1))
            }

            // Hide the half of the ring that passes behind the body.
            var mask = layer
            let ringFrame = rotation(ring.angle, about: ring.center)
            let back = Path(CGRect(x: c.x - R * 4, y: ring.center.y - R * 4, width: R * 8, height: R * 4)).applying(ringFrame)
            mask.opacity = 1
            mask.clip(to: back)
            mask.blendMode = .destinationOut
            let behind = smoothPath(NirMascotGeometry.bodyPoints(center: c, R: R * 1.02, squash: f.squash, t: f.t))
                .applying(rotation(f.tilt, about: CGPoint(x: c.x, y: c.y + R)))
            mask.fill(behind, with: .color(.black))
        }
    }

    /// The ring's ellipse starting at angle 0 and running the way SVG's does (clockwise on screen),
    /// so the dash spins the same way as the prototype.
    private static func ellipsePath(_ ring: NirRingGeometry) -> Path {
        let rx = ring.rx, ry = max(abs(ring.ry), 0.5)
        let k = 0.5522847498
        let cx = ring.center.x, cy = ring.center.y
        var p = Path()
        p.move(to: CGPoint(x: cx + rx, y: cy))
        p.addCurve(to: CGPoint(x: cx, y: cy + ry), control1: CGPoint(x: cx + rx, y: cy + ry * k), control2: CGPoint(x: cx + rx * k, y: cy + ry))
        p.addCurve(to: CGPoint(x: cx - rx, y: cy), control1: CGPoint(x: cx - rx * k, y: cy + ry), control2: CGPoint(x: cx - rx, y: cy + ry * k))
        p.addCurve(to: CGPoint(x: cx, y: cy - ry), control1: CGPoint(x: cx - rx, y: cy - ry * k), control2: CGPoint(x: cx - rx * k, y: cy - ry))
        p.addCurve(to: CGPoint(x: cx + rx, y: cy), control1: CGPoint(x: cx + rx * k, y: cy - ry), control2: CGPoint(x: cx + rx, y: cy - ry * k))
        p.closeSubpath()
        return p.applying(rotation(ring.angle, about: ring.center))
    }

    // MARK: Eyes

    /// One eye, the prototype's `eye()` with the Nirmaya soft-square style.
    private static func drawEye(_ expr: NirMascotExpression, side sx: Double, at p: CGPoint, w: Double, h: Double,
                                fore: Double, blink: Double, lean: Double, t: Double, color eyeColor: Color,
                                in ctx: inout GraphicsContext) {
        let x = p.x, y = p.y
        let W = w * fore
        let color = GraphicsContext.Shading.color(eyeColor)

        func cap(_ hh: Double, _ rot: Double = 0, _ dy: Double = 0) {
            let rect = CGRect(x: x - W * 0.68, y: y - hh * 0.42 + dy, width: W * 1.36, height: max(hh * 0.84, W * 0.9))
            ctx.fill(svgRoundedRect(rect, r: W * 0.52).applying(rotation(rot + lean * 0.4, about: p)), with: color)
        }
        func arc(up: Bool, _ k: Double = 1) {
            var path = Path()
            let endY = y + (up ? h * 0.15 : -h * 0.15)
            path.move(to: CGPoint(x: x - W * 1.1, y: endY))
            path.addQuadCurve(to: CGPoint(x: x + W * 1.1, y: endY), control: CGPoint(x: x, y: y + (up ? -h * 0.55 : h * 0.55) * k))
            ctx.stroke(path, with: color, style: StrokeStyle(lineWidth: W * 0.85, lineCap: .round))
        }
        func line(_ rot: Double = 0) {
            let rect = CGRect(x: x - W * 1.05, y: y - W * 0.38, width: W * 2.1, height: W * 0.76)
            ctx.fill(svgRoundedRect(rect, r: W * 0.38).applying(rotation(rot, about: p)), with: color)
        }
        func ellipse(_ rx: Double, _ ry: Double) {
            ctx.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), with: color)
        }

        let shut = blink > 0.55
        switch expr {
        case .dizzy:
            // A swirl spinning in opposite directions in each eye.
            var path = Path()
            let r0 = W * 0.9
            for k in 0...26 {
                let a = Double(k) * 0.55 + t * 5 * sx, rr = r0 * (1 - Double(k) / 30)
                let q = CGPoint(x: x + cos(a) * rr, y: y + sin(a) * rr)
                if k == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            ctx.stroke(path, with: color, style: StrokeStyle(lineWidth: W * 0.32, lineCap: .round, lineJoin: .round))
        case .happy: arc(up: true)
        case .laughing:
            var path = Path()
            // "> <": each eye points in towards the middle of the face.
            path.move(to: CGPoint(x: x + W * 0.9 * sx, y: y - h * 0.32))
            path.addLine(to: CGPoint(x: x - W * 0.7 * sx, y: y))
            path.addLine(to: CGPoint(x: x + W * 0.9 * sx, y: y + h * 0.32))
            ctx.stroke(path, with: color, style: StrokeStyle(lineWidth: W * 0.8, lineCap: .round, lineJoin: .round))
        case .sleepy: arc(up: false, 0.55)
        case .sad: if shut { line() } else { cap(h * 0.78, -18 * sx, h * 0.08) }
        case .wink: if sx > 0 { arc(up: true) } else if shut { line() } else { cap(h) }
        case .surprised: if shut { line() } else { ellipse(W * 0.95, W * 1.05) }
        case .scared: if shut { line() } else { ellipse(W * 0.7, W * 0.85) }
        case .suspicious: line(6 * sx)
        case .unimpressed:
            ctx.fill(svgRoundedRect(CGRect(x: x - W * 0.68, y: y, width: W * 1.36, height: h * 0.42), r: W * 0.52), with: color)
        case .angry: if shut { line() } else { cap(h * 0.85, 22 * sx) }
        case .confused: if shut { line() } else if sx < 0 { cap(h * 1.05) } else { cap(h * 0.6, 0, h * 0.05) }
        case .shy: if shut { line() } else { cap(h * 0.8, 0, h * 0.12) }
        case .excited: if shut { line() } else { cap(h * 1.18) }
        case .attentive: if shut { line() } else { cap(h * 1.12) }
        case .proud: arc(up: true, 0.7)
        case .curious: if shut { line() } else if sx > 0 { cap(h * 1.1) } else { cap(h * 0.9) }
        case .neutral: if shut { line() } else { cap(h * (1 - blink * 0.8)) }
        }
    }

    // MARK: Helpers

    private static func circle(_ c: CGPoint, _ r: Double) -> Path {
        Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    /// A soft round puff: a radial gradient (no blur) with `stops` = opacity at 0, 0.6 and 1.
    private static func softPuff(at p: CGPoint, radius r: Double, color: Color, opacity: Double, stops: [Double],
                                 in ctx: inout GraphicsContext) {
        guard opacity > 0.003, r > 0.1 else { return }
        let g = Gradient(stops: [
            .init(color: color.opacity(stops[0] * opacity), location: 0),
            .init(color: color.opacity(stops[1] * opacity), location: 0.6),
            .init(color: color.opacity(stops[2] * opacity), location: 1),
        ])
        ctx.fill(circle(p, r), with: .radialGradient(g, center: p, startRadius: 0, endRadius: r))
    }

    /// SVG `<rect rx>`: rx is clamped to half the width and (as ry) to half the height.
    private static func svgRoundedRect(_ rect: CGRect, r: Double) -> Path {
        Path(roundedRect: rect, cornerSize: CGSize(width: min(r, rect.width / 2), height: min(r, rect.height / 2)))
    }

    /// Rotation by `degrees` about a point.
    static func rotation(_ degrees: Double, about p: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: p.x, y: p.y).rotated(by: degrees * .pi / 180).translatedBy(x: -p.x, y: -p.y)
    }

    /// A closed Catmull-Rom spline through the points, as cubic Béziers (the prototype's `bodyPath`).
    static func smoothPath(_ pts: [CGPoint]) -> Path {
        var path = Path()
        let n = pts.count
        guard n > 2 else { return path }
        path.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            path.addCurve(to: p2,
                          control1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                          control2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
        }
        path.closeSubpath()
        return path
    }

    private static func boundingBox(_ pts: [CGPoint]) -> CGRect {
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        return CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
    }
}

extension Color {
    /// A colour from a 0xRRGGBB literal, used by the mascot.
    init(mascotHex hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: - Haptics

#if canImport(UIKit)
import CoreHaptics
import UIKit

/// Pokes buzz harder as a run of quick pokes goes on: light, medium, heavy, rigid, doubles while it
/// laughs, a heavy double while angry, and a strong rumble for the blast (Core Haptics where the
/// phone has it, a burst of heavy taps otherwise).
@MainActor
enum NirMascotHaptics {
    private static var engine: CHHapticEngine?

    static func poke(_ outcome: NirPokeRun.Outcome) {
        switch outcome {
        case .ignored:
            return
        case .blast:
            blast()
        case let .poke(n):
            switch n {
            case 1: impact(.light)
            case 2: impact(.medium)
            case 3: impact(.heavy)
            case 4: impact(.rigid)
            case 5: impact(.rigid); impact(.rigid, after: 0.08)
            case 6...10: impact(.heavy); impact(.rigid, after: 0.08)
            default: impact(.heavy); impact(.heavy, after: 0.13)
            }
        }
    }

    private static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, after delay: Double = 0, intensity: CGFloat = 1) {
        if delay <= 0 {
            UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity)
            }
        }
    }

    /// Heating taps that build for 0.55 s, then the burst: a sharp hit and a rumble that dies away.
    private static func blast() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            for (i, d) in [0, 0.15, 0.3, 0.45].enumerated() { impact(.medium, after: d, intensity: 0.4 + 0.15 * CGFloat(i)) }
            for d in [0.55, 0.62, 0.7, 0.8, 0.95, 1.1] { impact(.heavy, after: d) }
            return
        }
        do {
            if engine == nil {
                let e = try CHHapticEngine()
                e.isAutoShutdownEnabled = true
                e.resetHandler = { [weak e] in try? e?.start() }
                engine = e
            }
            guard let engine else { return }
            try engine.start()
            func param(_ id: CHHapticEvent.ParameterID, _ v: Float) -> CHHapticEventParameter { CHHapticEventParameter(parameterID: id, value: v) }
            var events: [CHHapticEvent] = [0, 0.15, 0.3, 0.45].enumerated().map { i, time in
                CHHapticEvent(eventType: .hapticTransient, parameters: [param(.hapticIntensity, 0.35 + 0.15 * Float(i)), param(.hapticSharpness, 0.6)],
                              relativeTime: time)
            }
            events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [param(.hapticIntensity, 1), param(.hapticSharpness, 1)],
                                        relativeTime: NirBlast.burst))
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [param(.hapticIntensity, 1), param(.hapticSharpness, 0.25)],
                                        relativeTime: NirBlast.burst, duration: 0.9))
            let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: NirBlast.burst, value: 1), .init(relativeTime: NirBlast.burst + 0.3, value: 0.7),
                .init(relativeTime: NirBlast.burst + 0.9, value: 0),
            ], relativeTime: 0)
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameterCurves: [fade]))
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            impact(.heavy); impact(.heavy, after: 0.55); impact(.heavy, after: 0.7)
        }
    }
}
#else
@MainActor
enum NirMascotHaptics {
    static func poke(_ outcome: NirPokeRun.Outcome) {}
}
#endif
