import SwiftUI

/// The ten states of the Nirmaya mascot. Geometry follows design/shared/NIRMAYA-NOTES.md (240 unit space, pivot at 120,218).
enum NirmayaState: String, CaseIterable {
    case idle, listening, thinking, working, speaking, concerned, confirm, done, sleeping, error
    var labelKey: String { "nirmaya.\(rawValue)" }
}

/// Spring-driven mascot drawn with Canvas inside a TimelineView. With Reduce Motion on it is a still pose.
struct NirmayaView: View {
    var state: NirmayaState = .idle
    var size: CGFloat = 120
    /// 0...1 mic level for listening, audio level for speaking. Zero means "use the built in pulse".
    var level: Double = 0
    var orb = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var changedAt = Date.distantPast
    @State private var prevLean: Double = 0
    @State private var appeared = Date()

    var body: some View {
        Group {
            if reduceMotion {
                Canvas { ctx, sz in Self.draw(ctx, sz, state: state, t: 0, since: 10, prevLean: leanTarget(state), level: level, still: true) }
            } else {
                TimelineView(.animation(minimumInterval: size < 70 ? 1.0 / 24 : 1.0 / 45)) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, sz in
                        Self.draw(ctx, sz, state: state, t: t, since: tl.date.timeIntervalSince(changedAt), prevLean: prevLean, level: level, still: false)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .onChange(of: state) { old, new in
            prevLean = Self.lean(old, t: Date().timeIntervalSinceReferenceDate, since: Date().timeIntervalSince(changedAt), prev: prevLean)
            changedAt = Date()
            _ = new
        }
        .accessibilityElement()
        .accessibilityLabel(Text(LocalizedStringKey(state.labelKey)))
    }

    private func leanTarget(_ s: NirmayaState) -> Double { Self.target(s) }

    // MARK: lean spring

    static func target(_ s: NirmayaState) -> Double {
        switch s { case .listening: -5; case .confirm: -3; default: 0 }
    }

    /// Stiffness 260, damping 18, mass 1: underdamped, about 0.45 s to settle.
    static func spring(_ since: Double) -> Double {
        let w0 = 16.12, zeta = 18.0 / (2 * w0)
        let wd = w0 * (1 - zeta * zeta).squareRoot()
        return exp(-zeta * w0 * since) * (cos(wd * since) + (zeta / (1 - zeta * zeta).squareRoot()) * sin(wd * since))
    }

    static func lean(_ s: NirmayaState, t: Double, since: Double, prev: Double) -> Double {
        let tg = target(s)
        return tg + (prev - tg) * spring(max(since, 0))
    }

    // MARK: drawing

    private static let body: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 120, y: 218))
        p.addCurve(to: CGPoint(x: 42, y: 128), control1: CGPoint(x: 62, y: 218), control2: CGPoint(x: 34, y: 174))
        p.addCurve(to: CGPoint(x: 152, y: 34), control1: CGPoint(x: 50, y: 84), control2: CGPoint(x: 96, y: 52))
        p.addCurve(to: CGPoint(x: 202, y: 144), control1: CGPoint(x: 172, y: 82), control2: CGPoint(x: 202, y: 102))
        p.addCurve(to: CGPoint(x: 120, y: 218), control1: CGPoint(x: 202, y: 188), control2: CGPoint(x: 172, y: 218))
        p.closeSubpath()
        return p
    }()

    private static func stroke(_ ctx: GraphicsContext, _ path: Path, _ color: Color, _ w: CGFloat, opacity: Double = 1) {
        ctx.stroke(path, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
    }

    private static func line(_ pts: [(CGFloat, CGFloat)]) -> Path {
        var p = Path(); p.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
        for q in pts.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
        return p
    }

    private static func quad(_ a: (CGFloat, CGFloat), _ c: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> Path {
        var p = Path(); p.move(to: CGPoint(x: a.0, y: a.1)); p.addQuadCurve(to: CGPoint(x: b.0, y: b.1), control: CGPoint(x: c.0, y: c.1)); return p
    }

    private static func blink(_ t: Double) -> Double {
        // every 5 s plus jitter 0 to 1.5 s. Close 80 ms, open 120 ms, down to 0.08.
        let cycle = floor(t / 5.75)
        let jitter = (sin(cycle * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
        let start = abs(jitter) * 1.5 + 4.0
        let p = t - cycle * 5.75
        if p < start { return 1 }
        let d = p - start
        if d < 0.08 { return 1 - 0.92 * d / 0.08 }
        if d < 0.20 { return 0.08 + 0.92 * (d - 0.08) / 0.12 }
        return 1
    }

    static func draw(_ ctx0: GraphicsContext, _ sz: CGSize, state: NirmayaState, t: Double, since: Double, prevLean: Double, level: Double, still: Bool) {
        var ctx = ctx0
        let s = min(sz.width, sz.height) / 240
        ctx.scaleBy(x: s, y: s)
        let neem500 = Color(hex: 0x2E8A68), neem300 = Color(hex: 0x7FB89F), neem600 = Color(hex: 0x1F6F54), neem900 = Color(hex: 0x0E3527), saffron = Color(hex: 0xE0A030)

        func sin01(_ period: Double) -> Double { still ? 0.5 : (1 - cos(2 * .pi * t / period)) / 2 }

        // Decorations behind the body
        if state == .thinking {
            var c = ctx; c.translateBy(x: 120, y: 128); c.rotate(by: .radians(still ? 0 : 2 * .pi * t / 10)); c.translateBy(x: -120, y: -128)
            c.stroke(Path(ellipseIn: CGRect(x: 10, y: 18, width: 220, height: 220)), with: .color(neem300.opacity(0.8)), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 12]))
            c.fill(Path(ellipseIn: CGRect(x: 223, y: 121, width: 14, height: 14)), with: .color(saffron))
        }
        if state == .working {
            let a = still ? 0 : 2 * .pi * t / 2.8
            for (i, (r, col, rad)) in [(104.0, saffron, 7.0), (104.0, neem300, 6.0), (104.0, neem300, 6.0)].enumerated() {
                let ang = a + Double(i) * 2 * .pi / 3
                let x = 120 + r * cos(ang), y = 128 + r * sin(ang)
                ctx.fill(Path(ellipseIn: CGRect(x: x - rad, y: y - rad, width: rad * 2, height: rad * 2)), with: .color(col))
            }
        }

        // ground shadow
        ctx.fill(Path(ellipseIn: CGRect(x: 64, y: 222, width: 112, height: 12)), with: .color(neem900.opacity(0.14)))

        // lean and breath transforms around the base pivot
        let lean = lean(state, t: t, since: since, prev: prevLean)
        var b = ctx
        var bob = 0.0
        if state == .confirm && !still { bob = -4 * sin01(2.6) }
        if state == .done && !still { let u = (t.truncatingRemainder(dividingBy: 3.2)); bob = u < 0.6 ? 7 * sin(u / 0.6 * .pi) : 0 }
        var wobble = 0.0
        if state == .error && !still { wobble = 2.5 * sin(2 * .pi * t / 4) * (t.truncatingRemainder(dividingBy: 4) < 1 ? 1 : 0.2) }
        let period: Double = state == .concerned ? 5 : (state == .sleeping ? 6 : 4)
        var sx = 1 + 0.015 * sin01(period), sy = 1 + 0.035 * sin01(period)
        var mouthOpen = 0.5
        if state == .speaking {
            let l = level > 0 ? level : (still ? 0.5 : 0.5 + 0.5 * sin(2 * .pi * t / 0.9))
            mouthOpen = 0.45 + 0.55 * l
            let pulse = 1 + 0.045 * l
            sx = pulse; sy = pulse
        }
        b.translateBy(x: 0, y: bob)
        b.translateBy(x: 120, y: 218)
        b.rotate(by: .degrees(lean + wobble))
        b.scaleBy(x: sx, y: sy)
        b.translateBy(x: -120, y: -218)

        b.fill(body, with: .color(neem500))
        var sheen = Path(); sheen.move(to: CGPoint(x: 62, y: 150)); sheen.addCurve(to: CGPoint(x: 110, y: 66), control1: CGPoint(x: 56, y: 116), control2: CGPoint(x: 78, y: 84))
        stroke(b, sheen, neem300, 5, opacity: 0.55)
        var rib = Path(); rib.move(to: CGPoint(x: 120, y: 217)); rib.addLine(to: CGPoint(x: 120, y: 188)); rib.move(to: CGPoint(x: 127, y: 104)); rib.addCurve(to: CGPoint(x: 150, y: 52), control1: CGPoint(x: 134, y: 86), control2: CGPoint(x: 142, y: 68))
        stroke(b, rib, neem600, 3, opacity: 0.6)
        var tip = Path(); tip.move(to: CGPoint(x: 152, y: 34)); tip.addCurve(to: CGPoint(x: 171, y: 66), control1: CGPoint(x: 158, y: 48), control2: CGPoint(x: 164, y: 58))
        tip.addCurve(to: CGPoint(x: 142, y: 50), control1: CGPoint(x: 160, y: 58), control2: CGPoint(x: 150, y: 56)); tip.closeSubpath()
        b.fill(tip, with: .color(saffron))

        // eyes
        let bl = (still || state == .sleeping || state == .done) ? 1 : blink(t)
        func eye(_ cx: CGFloat, pupil: CGPoint, pr: CGFloat, ry: CGFloat = 14, scale: CGFloat = 1) {
            var e = b
            e.translateBy(x: cx, y: 132); e.scaleBy(x: scale, y: scale * bl); e.translateBy(x: -cx, y: -132)
            e.fill(Path(ellipseIn: CGRect(x: cx - 12, y: 132 - ry, width: 24, height: ry * 2)), with: .color(.white))
            e.fill(Path(ellipseIn: CGRect(x: pupil.x - pr, y: pupil.y - pr, width: pr * 2, height: pr * 2)), with: .color(neem900))
        }
        switch state {
        case .sleeping:
            stroke(b, quad((84, 131), (96, 142), (108, 131)), neem900, 4); stroke(b, quad((134, 131), (146, 142), (158, 131)), neem900, 4)
        case .done:
            stroke(b, quad((84, 136), (96, 120), (108, 136)), neem900, 4); stroke(b, quad((134, 136), (146, 120), (158, 136)), neem900, 4)
        case .listening:
            let dx = -1.0 + level * 1.5
            eye(96, pupil: CGPoint(x: 96 + dx, y: 132), pr: 7, scale: 1.14); eye(146, pupil: CGPoint(x: 146 + dx, y: 132), pr: 7, scale: 1.14)
        case .thinking:
            eye(96, pupil: CGPoint(x: 99, y: 128), pr: 6.5); eye(146, pupil: CGPoint(x: 149, y: 128), pr: 6.5)
        case .working:
            eye(96, pupil: CGPoint(x: 96, y: 135), pr: 6.5); eye(146, pupil: CGPoint(x: 146, y: 135), pr: 6.5)
        case .confirm:
            eye(96, pupil: CGPoint(x: 99, y: 135), pr: 6.5); eye(146, pupil: CGPoint(x: 149, y: 135), pr: 6.5)
        case .concerned:
            eye(96, pupil: CGPoint(x: 96, y: 134), pr: 6.5); eye(146, pupil: CGPoint(x: 146, y: 134), pr: 6.5)
        case .error:
            eye(96, pupil: CGPoint(x: 93, y: 129), pr: 6.5)
            var e = b; e.translateBy(x: 146, y: 132); e.scaleBy(x: 1, y: bl); e.translateBy(x: -146, y: -132)
            e.fill(Path(ellipseIn: CGRect(x: 134, y: 120, width: 24, height: 24)), with: .color(.white))
            e.fill(Path(ellipseIn: CGRect(x: 138, y: 124, width: 10, height: 10)), with: .color(neem900))
        default:
            eye(96, pupil: CGPoint(x: 96, y: 133), pr: 6.5); eye(146, pupil: CGPoint(x: 146, y: 133), pr: 6.5)
        }

        // brows and mouth
        if state == .concerned {
            stroke(b, line([(80, 114), (108, 106)]), neem900, 3.5); stroke(b, line([(134, 106), (162, 114)]), neem900, 3.5)
        }
        if state == .error {
            stroke(b, quad((82, 110), (96, 102), (110, 108)), neem900, 3.5); stroke(b, line([(136, 112), (158, 114)]), neem900, 3.5)
        }
        switch state {
        case .speaking:
            var m = b; m.translateBy(x: 121, y: 170); m.scaleBy(x: 1, y: mouthOpen); m.translateBy(x: -121, y: -170)
            m.fill(Path(ellipseIn: CGRect(x: 112, y: 163, width: 18, height: 14)), with: .color(neem900))
        case .thinking: stroke(b, line([(110, 169), (132, 169)]), neem900, 3.5)
        case .concerned: stroke(b, quad((110, 170), (121, 167), (132, 170)), neem900, 3.5)
        case .listening, .sleeping: stroke(b, quad((112, 168), (121, 172), (130, 168)), neem900, 3.5)
        case .working: stroke(b, quad((110, 168), (121, 174), (132, 168)), neem900, 3.5)
        case .done: stroke(b, quad((104, 164), (121, 184), (138, 164)), neem900, 3.5)
        case .error:
            var p = Path(); p.move(to: CGPoint(x: 108, y: 170)); p.addQuadCurve(to: CGPoint(x: 120, y: 170), control: CGPoint(x: 114, y: 165)); p.addQuadCurve(to: CGPoint(x: 132, y: 170), control: CGPoint(x: 126, y: 175))
            stroke(b, p, neem900, 3.5)
        default: stroke(b, quad((108, 166), (121, 177), (134, 166)), neem900, 3.5)
        }

        // decorations in front, drawn in the lean-free frame so they stay put
        switch state {
        case .listening:
            let pulse = still ? 1.0 : 0.7 + 0.3 * sin01(1.4)
            stroke(ctx, quad((30, 112), (22, 130), (30, 148)), neem300, 4, opacity: pulse)
            stroke(ctx, quad((16, 100), (4, 130), (16, 160)), neem300, 4, opacity: 1.2 - pulse)
        case .speaking:
            let w = still ? 0.9 : 0.6 + 0.4 * sin01(0.9)
            stroke(ctx, quad((214, 120), (226, 136), (214, 152)), neem300, 4, opacity: w)
            stroke(ctx, quad((226, 108), (244, 136), (226, 164)), neem300, 4, opacity: 1.3 - w)
        case .confirm:
            var c = ctx; c.translateBy(x: 0, y: bob)
            c.fill(Path(roundedRect: CGRect(x: 150, y: 150, width: 58, height: 42), cornerRadius: 7), with: .color(.white))
            c.stroke(Path(roundedRect: CGRect(x: 150, y: 150, width: 58, height: 42), cornerRadius: 7), with: .color(Color(hex: 0x185A44)), lineWidth: 3)
            stroke(c, line([(160, 164), (196, 164)]), neem300, 4); stroke(c, line([(160, 174), (186, 174)]), neem300, 4)
            c.fill(Path(ellipseIn: CGRect(x: 194, y: 178, width: 8, height: 8)), with: .color(saffron))
            c.fill(Path(ellipseIn: CGRect(x: 146, y: 189, width: 20, height: 14)), with: .color(neem600))
        case .done:
            let u = still ? 0.5 : min(1, t.truncatingRemainder(dividingBy: 3.2) / 0.5)
            var c = ctx; c.translateBy(x: 206, y: 58); c.scaleBy(x: 0.4 + 0.6 * u, y: 0.4 + 0.6 * u); c.translateBy(x: -206, y: -58)
            var sp = Path(); for (i, q) in [(206, 40), (210, 54), (224, 58), (210, 62), (206, 76), (202, 62), (188, 58), (202, 54)].enumerated() { i == 0 ? sp.move(to: CGPoint(x: q.0, y: q.1)) : sp.addLine(to: CGPoint(x: q.0, y: q.1)) }
            sp.closeSubpath()
            c.fill(sp, with: .color(saffron.opacity(still ? 1 : (t.truncatingRemainder(dividingBy: 3.2) < 1.8 ? 1 : 0.4))))
        case .sleeping:
            let f = still ? 0 : -6 * sin01(6)
            var c = ctx; c.translateBy(x: 0, y: f)
            stroke(c, line([(196, 70), (214, 70), (196, 90), (214, 90)]), neem300, 4)
            stroke(c, line([(218, 36), (230, 36), (218, 50), (230, 50)]), neem300, 4)
        case .error:
            stroke(ctx, quad((196, 56), (196, 40), (210, 40)), neem300, 5)
            var q = Path(); q.move(to: CGPoint(x: 210, y: 40)); q.addQuadCurve(to: CGPoint(x: 224, y: 52), control: CGPoint(x: 224, y: 40)); q.addQuadCurve(to: CGPoint(x: 210, y: 68), control: CGPoint(x: 224, y: 62)); q.addLine(to: CGPoint(x: 210, y: 76))
            stroke(ctx, q, neem300, 5)
            ctx.fill(Path(ellipseIn: CGRect(x: 206.5, y: 86.5, width: 7, height: 7)), with: .color(neem300))
        default: break
        }
    }
}

/// The 60 pt orb in the tab bar and other small uses: mascot on a neem tinted disc.
struct NirmayaOrb: View {
    var state: NirmayaState = .idle
    var size: CGFloat = 60
    var body: some View {
        ZStack {
            Circle().fill(Color.neem50)
            NirmayaView(state: state, size: size * 0.87)
        }
        .frame(width: size, height: size)
    }
}
