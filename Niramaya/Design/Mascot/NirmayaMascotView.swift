import SwiftUI
import UIKit

/// The Nirmaya mascot: a soft body, a ring orbiting its waist and eyes that carry the expression.
///
/// One `TimelineView` (capped at 60 fps) steps `NirmayaMascotEngine` and one `Canvas` draws the
/// frame (`NirmayaMascotDrawing`). Decorative for accessibility: the assistant's status line
/// carries the meaning. Under Reduce Motion it redraws four times a second from a still pose.
struct NirmayaMascotView: View {
    /// Diameter of the body area. The layout is `size * 1.72` square; the ring and bubble may draw
    /// past the body.
    var size: CGFloat = 176
    /// Kept for the call sites that draw the page background themselves; the mascot has no backdrop.
    var drawsBackdrop = false
    var input: () -> NirmayaMascotInput

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var ownEngine = NirmayaMascotEngine()
    private let sharedEngine: NirmayaMascotEngine?

    private var engine: NirmayaMascotEngine { sharedEngine ?? ownEngine }

    /// Driven by the assistant: the `OrbSignal` is mapped onto the mascot every frame.
    init(size: CGFloat = 176, drawsBackdrop: Bool = false, engine: NirmayaMascotEngine? = nil, signal: @escaping () -> OrbSignal) {
        self.size = size
        self.drawsBackdrop = drawsBackdrop
        self.input = {
            let s = signal()
            return NirmayaMascotInput.from(s.state, userLevel: s.isMuted ? 0 : s.userLevel, agentLevel: s.agentLevel,
                                           muted: s.isMuted, typing: s.isTyping, micUnavailable: s.micUnavailable,
                                           needsYou: s.needsYou)
        }
        sharedEngine = engine
    }

    var body: some View {
        let side = size * 1.72
        Group {
            if reduceMotion {
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    canvas(date: context.date)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                    canvas(date: context.date)
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    private func canvas(date: Date) -> some View {
        let frame = engine.step(now: date.timeIntervalSinceReferenceDate, input: input(), reduceMotion: reduceMotion)
        let R = NirmayaMascotGeometry.radius(size: Double(size))
        let canvasSide = size * 2.7
        // On a light background the cream ring and white marks would vanish, so they turn deep slate.
        let light = colorScheme == .light
        var look = NirmayaMascotLook.nirmaya
        if light { look.ring = Color(mascotHex: 0x2F4B63) }
        return Canvas(rendersAsynchronously: false) { context, canvasSize in
            NirmayaMascotDrawing.draw(frame, R: R, look: look, lightStage: light, in: &context, size: canvasSize)
        }
        .frame(width: canvasSide, height: canvasSide)
        .frame(width: size * 1.72, height: size * 1.72)
        .allowsHitTesting(false)
    }
}

/// The mascot's colours: body gradient stops, eye colour, ring colour.
struct NirmayaMascotLook: Equatable {
    var bodyStops: [Color]
    var eyes: Color
    var ring: Color

    /// The one look: a warm pink gradient, ink eyes and a cream ring.
    static let nirmaya = NirmayaMascotLook(
        bodyStops: [Color(mascotHex: 0xD9708F), Color(mascotHex: 0xF0A3A8), Color(mascotHex: 0xFCE4CA)],
        eyes: Color(mascotHex: 0x1A1A1A), ring: Color(mascotHex: 0xE6E0D1))
}

// MARK: - Drawing

/// Draws one `NirmayaMascotFrame`: body, ears, face, ring, bubble and badges.
enum NirmayaMascotDrawing {
    private static let blushColor = Color(mascotHex: 0xFF8FA3)
    private static let pingBlue = Color(mascotHex: 0x4D8DFF)
    private static let bubbleBlue = Color(mascotHex: 0x3D7FF0)
    private static let mouthColor = Color(mascotHex: 0x0D1620)

    static func draw(_ f: NirmayaMascotFrame, R: Double, look: NirmayaMascotLook, lightStage: Bool,
                     in context: inout GraphicsContext, size: CGSize) {
        let markColor = lightStage ? Color(mascotHex: 0x2F4B63) : Color(mascotHex: 0xE9EBEF)
        let smokeColor = lightStage ? Color(mascotHex: 0x7D8FA0) : Color(mascotHex: 0xC9D3DD)
        let c = NirmayaMascotGeometry.center(in: size, frame: f, R: R)
        let u = NirmayaMascotGeometry.px(R)
        let t = f.t
        let eyes = NirmayaMascotGeometry.eyes(center: c, R: R, frame: f)
        let pivot = CGPoint(x: c.x, y: c.y + R)
        let stage = context

        let tilt = rotation(f.tilt, about: pivot)
        let bodyPts = NirmayaMascotGeometry.bodyPoints(center: c, R: R, squash: f.squash, t: t)
        let body = smoothPath(bodyPts)
        let gradientAngle = NirmayaMascotGeometry.gradientAngle(t: t, gazeX: f.gazeX)
        func bodyShading(in box: CGRect) -> GraphicsContext.Shading {
            let g = NirmayaMascotGeometry.gradientPoints(angle: gradientAngle, in: box)
            return .linearGradient(Gradient(colors: look.bodyStops), startPoint: g.start, endPoint: g.end)
        }

        // Ears, behind the body so their roots tuck under the head.
        var back = stage
        if f.ears > 0.01 { drawEars(f, center: c, R: R, tilt: tilt, look: look, shading: bodyShading, in: &back) }

        // Body, eyes and blush tilt together about the bottom of the body.
        var bodyCtx = stage
        bodyCtx.concatenate(tilt)
        bodyCtx.fill(body, with: bodyShading(in: boundingBox(bodyPts)))

        // The face is drawn tilted and clipped to the body.
        drawFace(f, eyes: eyes, center: c, R: R, look: look, tilt: tilt, in: stage)
        if f.blush > 0.01 {
            for side in [-1.0, 1.0] {
                let bx = (eyes.left.x + eyes.right.x) / 2 + side * eyes.spacing * 1.25
                let by = eyes.left.y + eyes.height * 0.75
                let rx = eyes.width * 0.9, ry = eyes.width * 0.4
                bodyCtx.fill(Path(ellipseIn: CGRect(x: bx - rx, y: by - ry, width: rx * 2, height: ry * 2)),
                             with: .color(blushColor.opacity(0.55 * f.blush)))
            }
        }

        // The ring, passing behind the body and in front of it. Blue while a safety question
        // waits (flashing on each ping).
        let needMix = min(max(f.needA * 0.55 + f.needA * (1 - f.ping) * 0.45, 0), 1)
        var ringColor = look.ring
        if needMix > 0.001 { ringColor = ringColor.mix(with: pingBlue, by: needMix, in: .device) }
        var front = stage
        drawRing(NirmayaMascotGeometry.ring(center: c, R: R, frame: f), color: ringColor, frame: f, R: R, center: c, in: &front)

        // Error: a little question mark.
        if f.question > 0.01 {
            let fs = R * 0.45
            let text = front.resolve(Text("?").font(.system(size: fs, weight: .heavy))
                .foregroundStyle(markColor.opacity((0.6 + 0.4 * sin(t * 3)) * f.question)))
            front.draw(text, at: CGPoint(x: c.x + R * 0.95, y: c.y - R * 0.8 + fs * 0.22), anchor: .bottomLeading)
        }

        // Asleep: soft puffs of breath drift up and fade, and z's.
        for pf in f.puffs {
            let p = pf.age / 3.6
            let x = c.x + R * (0.55 + pf.x) + p * R * 0.5, y = c.y - R * 0.55 - p * R * 1.3
            let r = R * (0.07 + p * 0.22) * pf.s
            let op = sin(min(1, p * 1.4) * .pi) * 0.55 * f.sleepZs
            for (dx, dy, k) in [(0.0, 0.0, 1.0), (-0.55, 0.25, 0.7), (0.5, 0.3, 0.6)] {
                softPuff(at: CGPoint(x: x + r * dx, y: y + r * dy), radius: r * k, color: smokeColor, opacity: op,
                         stops: [0.9, 0.45, 0], in: &front)
            }
        }
        if f.sleepZs > 0.01 {
            for z in NirmayaMascotGeometry.sleepZs(center: c, R: R, t: t) {
                let text = front.resolve(Text("z").font(.system(size: z.size, weight: .heavy))
                    .foregroundStyle(markColor.opacity(z.opacity * f.sleepZs)))
                front.draw(text, at: CGPoint(x: z.origin.x, y: z.origin.y + z.size * 0.22), anchor: .bottomLeading)
            }
        }

        // Sparkles after a sent message.
        for s in f.sparks {
            let d = R * 1.1 + s.distance * NirmayaMascotGeometry.phoneScale * u
            let r = R * 0.05 * s.life
            front.fill(circle(CGPoint(x: c.x + cos(s.angle) * d, y: c.y + sin(s.angle) * d), r), with: .color(.white.opacity(s.life)))
        }

        if f.needA > 0.02 { drawBubble(f, center: c, R: R, in: front) }
        if f.micOff > 0.02 { drawMicBadge(f, center: c, R: R, in: front) }
    }

    // MARK: Ears

    /// Two rounded ears in the body's colours with a lighter inner ear.
    private static func drawEars(_ f: NirmayaMascotFrame, center c: CGPoint, R: Double, tilt: CGAffineTransform, look: NirmayaMascotLook,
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
    private static func drawFace(_ f: NirmayaMascotFrame, eyes: NirmayaMascotGeometry.Eyes, center c: CGPoint, R: Double,
                                 look: NirmayaMascotLook, tilt: CGAffineTransform, in stage: GraphicsContext) {
        let t = f.t
        var face = stage
        face.clip(to: smoothPath(NirmayaMascotGeometry.bodyPoints(center: c, R: R * 0.97, squash: f.squash, t: t)).applying(tilt))
        face.concatenate(tilt)
        let eyeY = eyes.left.y
        let ex = (eyes.left.x + eyes.right.x) / 2 - c.x

        let eyeColor = look.eyes
        // An expression change cross-fades the old eye shape into the new one (under a blink).
        let fading = f.expressionMix < 1 && f.previousExpression != f.expression
        for (expr, weight) in fading ? [(f.previousExpression, 1 - f.expressionMix), (f.expression, f.expressionMix)] : [(f.expression, 1.0)] {
            var ctx = face
            ctx.opacity = f.eyeOpacity * weight
            for (side, p, fore) in [(-1.0, eyes.left, eyes.foreLeft), (1.0, eyes.right, eyes.foreRight)] {
                drawEye(expr, side: side, at: p, w: eyes.width, h: eyes.height, fore: fore, blink: f.blink,
                        lean: eyes.lean, color: eyeColor, in: &ctx)
            }
        }

        // Raised soft brows: listening carefully (lifting as you speak up), or wanting your attention.
        let browA = max(f.focus, f.needA)
        if browA > 0.02, ![.happy, .sleepy, .wink].contains(f.expression) {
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

        // The yawn: a small dark mouth opens below the eyes and closes again.
        if f.yawn > 0.02 {
            let rx = R * 0.1 * (0.6 + 0.4 * f.yawn), ry = R * 0.15 * f.yawn
            let p = CGPoint(x: c.x + ex * 0.6, y: eyeY + R * 0.44)
            face.fill(Path(ellipseIn: CGRect(x: p.x - rx, y: p.y - ry, width: rx * 2, height: ry * 2)),
                      with: .color(mouthColor.opacity(0.85 * min(1, f.yawn * 2))))
        }
    }

    // MARK: Needs you

    /// A blue notification bubble with a bell above the right shoulder, joined by two
    /// thought dots; it pops in with a bounce, bobs, and the bell wiggles on each ping.
    private static func drawBubble(_ f: NirmayaMascotFrame, center c: CGPoint, R: Double, in stage: GraphicsContext) {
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
    }

    // MARK: Mic unavailable

    /// A small grey "mic off" badge beside Nirmaya's shoulder; Nirmaya glances at it now and then.
    private static func drawMicBadge(_ f: NirmayaMascotFrame, center c: CGPoint, R: Double, in stage: GraphicsContext) {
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

    // MARK: Ring

    private static func drawRing(_ ring: NirmayaRingGeometry, color: Color, frame f: NirmayaMascotFrame, R: Double,
                                 center c: CGPoint, in context: inout GraphicsContext) {
        context.drawLayer { layer in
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
            if f.needA > 0.05, f.ping < 1 {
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
            let behind = smoothPath(NirmayaMascotGeometry.bodyPoints(center: c, R: R * 1.02, squash: f.squash, t: f.t))
                .applying(rotation(f.tilt, about: CGPoint(x: c.x, y: c.y + R)))
            mask.fill(behind, with: .color(.black))
        }
    }

    /// The ring's ellipse starting at angle 0 and running the way SVG's does (clockwise on screen),
    /// so the dash spins clockwise.
    private static func ellipsePath(_ ring: NirmayaRingGeometry) -> Path {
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

    /// One eye, in the Nirmaya soft-square style.
    private static func drawEye(_ expr: NirmayaMascotExpression, side sx: Double, at p: CGPoint, w: Double, h: Double,
                                fore: Double, blink: Double, lean: Double, color eyeColor: Color,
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
        case .happy: arc(up: true)
        case .sleepy: arc(up: false, 0.55)
        case .sad: if shut { line() } else { cap(h * 0.78, -18 * sx, h * 0.08) }
        case .wink: if sx > 0 { arc(up: true) } else if shut { line() } else { cap(h) }
        case .surprised: if shut { line() } else { ellipse(W * 0.95, W * 1.05) }
        case .confused: if shut { line() } else if sx < 0 { cap(h * 1.05) } else { cap(h * 0.6, 0, h * 0.05) }
        case .excited: if shut { line() } else { cap(h * 1.18) }
        case .attentive: if shut { line() } else { cap(h * 1.12) }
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

    /// A closed Catmull-Rom spline through the points, as cubic Béziers (a body outline).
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

/// Small taps for what the mascot does: listening starts, a safety question pings, an error, a
/// message is sent. Nothing fires on a plain idle or speaking change.
@MainActor
enum NirmayaMascotHaptics {
    static func state(_ state: NirmayaMascotState) {
        switch state {
        case .listening: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .idle, .thinking, .speaking, .needsYou: break
        }
    }

    static func ping() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }

    static func sent() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}
