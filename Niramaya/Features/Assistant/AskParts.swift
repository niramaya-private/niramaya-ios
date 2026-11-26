import SwiftUI

// Small building blocks of the Ask screen: avatar, bubbles, citation badges, steps, source chips, listen button.

enum AskFmt {
    static func day(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return L.t("ask.day.today") }
        if cal.isDateInYesterday(d) { return L.t("ask.day.yesterday") }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(L.locale))
    }
    static func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    /// The kind of record a citation points at: an icon and a short word.
    static func kind(_ type: String) -> (icon: String, label: String) {
        let t = type.lowercased()
        let pairs: [(String, String, String)] = [
            ("medic", "pills.fill", "source.medicine"), ("dose", "pills.fill", "source.medicine"), ("allerg", "exclamationmark.triangle.fill", "source.allergy"),
            ("lab", "testtube.2", "source.lab"), ("prescription", "doc.text.fill", "source.prescription"), ("rx", "doc.text.fill", "source.prescription"),
            ("consult", "stethoscope", "source.consult"), ("visit", "stethoscope", "source.visit_note"), ("appoint", "calendar", "source.appointment"),
            ("vital", "heart.text.square.fill", "source.vital"), ("condition", "cross.case.fill", "source.condition"), ("profile", "person.fill", "source.profile"),
            ("safety", "checkmark.shield.fill", "source.safety"), ("care", "list.clipboard.fill", "source.care_plan"),
        ]
        if let p = pairs.first(where: { t.contains($0.0) }) { return (p.1, L.t(p.2)) }
        return ("doc.text.fill", type.replacingOccurrences(of: "_", with: " ").capitalized)
    }
}

/// The assistant's face beside its messages: a flat mint square with pine eyes and the saffron ring.
struct AskAvatar: View {
    var size: CGFloat = 28
    var live: OrbState?

    var body: some View {
        Group {
            if let live { MascotBadge(size: size, state: live) } else { still }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var still: some View {
        ZStack {
            Ellipse().strokeBorder(NirColor.saffron, lineWidth: size * 0.07).frame(width: size * 0.92, height: size * 0.36).rotationEffect(.degrees(-14)).offset(y: size * 0.18)
            RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(NirColor.mint).frame(width: size * 0.68, height: size * 0.68).offset(y: -size * 0.03)
            HStack(spacing: size * 0.16) {
                Capsule().fill(NirColor.pine).frame(width: size * 0.09, height: size * 0.15)
                Capsule().fill(NirColor.pine).frame(width: size * 0.09, height: size * 0.15)
            }.offset(y: -size * 0.06)
        }
    }
}

/// A flat pine dot with the number of a source. Used inline in the answer and on the source chips.
struct CiteBadge: View {
    let n: Int
    var size: CGFloat = 18
    var body: some View {
        Text(verbatim: "\(n)").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(NirColor.mint)
            .frame(width: size, height: size).background(NirColor.pine, in: Circle())
    }
}

/// The question, on the right, in pine with paper coloured letters.
struct AskUserBubble: View {
    let turn: AskTurn
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(verbatim: turn.question).font(.ui(16)).foregroundStyle(NirColor.background)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(NirColor.pine, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20, style: .continuous))
            HStack(spacing: 6) {
                if turn.viaVoice { StateChip(.draft, "ask.transcript_draft") }
                Text(verbatim: Fmt.time(turn.createdAt)).font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 44)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: L.t("ask.you") + ": " + turn.question))
    }
}

/// A white card on the left that holds whatever Nirmaya says. The top left corner is the tail.
let askCardShape = UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous)

struct AskCard<Content: View>: View {
    var fill: Color = NirColor.surface
    var stroke: Color = NirColor.rule
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: askCardShape)
            .overlay(askCardShape.strokeBorder(stroke, lineWidth: 1))
    }
}

/// The steps the assistant took: rows with a spinner then a check while it works, one "Done in 3 steps" line once it is done.
struct AskSteps: View {
    let steps: [AskStep]
    let running: Bool
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var shown: [AskStep] { steps.isEmpty && running ? [AskStep(id: "plan")] : steps }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if running || open {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(shown) { row($0) }
                }
                .padding(.top, running ? 0 : 10)
                .transition(.opacity)
            }
            if !running && !steps.isEmpty {
                Button { Haptic.selection(); withAnimation(reduce ? nil : .snappy(duration: 0.22)) { open.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NirColor.onField).frame(width: 18, height: 18).background(NirColor.mint, in: Circle())
                        Text(verbatim: L.t("ask.steps.done", steps.count)).font(.ui(13, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(NirColor.dim2).rotationEffect(.degrees(open ? 180 : 0))
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text(open ? "ask.steps.hide" : "ask.steps.show"))
                .accessibilityIdentifier("steps-toggle")
            }
        }
        .animation(reduce ? nil : .easeOut(duration: 0.2), value: steps)
        .accessibilityIdentifier("steps")
    }

    private func row(_ st: AskStep) -> some View {
        HStack(spacing: 10) {
            ZStack {
                if st.done {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NirColor.onField).frame(width: 20, height: 20).background(NirColor.mint, in: Circle())
                } else {
                    ProgressView().controlSize(.small).tint(NirColor.pine2).frame(width: 20, height: 20)
                }
            }
            Text(verbatim: L.t("ask.step." + st.id)).font(.ui(14.5, st.done ? .ui : .uiMedium, relativeTo: .subheadline))
                .foregroundStyle(st.done ? NirColor.dim2 : NirColor.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// One source under an answer: the number, a kind icon and a short word. Opens the sheet with the exact text.
struct AskSourceChip: View {
    let n: Int
    let cite: AskCite
    let action: () -> Void
    var body: some View {
        let k = AskFmt.kind(cite.sourceType)
        Button { Haptic.selection(); action() } label: {
            HStack(spacing: 7) {
                CiteBadge(n: n)
                Image(systemName: k.icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(NirColor.pine2)
                Text(verbatim: k.label).font(.ui(13.5, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.ink).lineLimit(1)
            }
            .padding(.leading, 6).padding(.trailing, 12).frame(height: 34)
            .background(NirColor.wash, in: Capsule())
            .frame(minHeight: NirSpace.tapTarget).contentShape(Capsule())
        }
        .buttonStyle(.kitPress)
        .accessibilityLabel(Text(verbatim: L.t("source.label") + " \(n): " + k.label)).accessibilityValue(Text(verbatim: cite.text))
        .accessibilityIdentifier("source-\(n)")
    }
}

/// Listen and Stop in one button. While it is reading, the capsule fills from the left as it goes.
struct AskListenButton: View {
    let playing: Bool
    let progress: Double
    let action: () -> Void
    var body: some View {
        Button { Haptic.light(); action() } label: {
            HStack(spacing: 7) {
                Image(systemName: playing ? "stop.fill" : "speaker.wave.2.fill").font(.system(size: 12, weight: .bold))
                Text(playing ? "ask.stop_listening" : "ask.listen").font(.ui(13.5, .uiStrong, relativeTo: .footnote)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(playing ? NirColor.background : NirColor.ink)
            .padding(.horizontal, 14).frame(height: 34)
            .background {
                ZStack(alignment: .leading) {
                    Capsule().fill(playing ? NirColor.pine : NirColor.wash)
                    if playing { GeometryReader { g in Capsule().fill(NirColor.pine2).frame(width: g.size.width * max(0.08, progress)) }.clipShape(Capsule()) }
                }
            }
            .frame(minHeight: NirSpace.tapTarget).contentShape(Capsule())
        }
        .buttonStyle(.kitPress)
        .accessibilityIdentifier("listen")
    }
}

/// Day header between turns.
struct AskDayHeader: View {
    let date: Date
    var body: some View {
        Text(verbatim: AskFmt.day(date)).font(.ui(12, .uiMedium, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
            .padding(.horizontal, 12).frame(height: 24).background(NirColor.wash, in: Capsule())
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Thin vertical bars, newest on the right, driven by the real level.
struct AskWaveform: View {
    let bars: [Double]
    var color: Color = .white
    var barWidth: CGFloat = 2.5
    var gap: CGFloat = 2.5
    var maxHeight: CGFloat = 24
    var body: some View {
        GeometryReader { g in
            let count = max(1, min(bars.count, Int((g.size.width + gap) / (barWidth + gap))))
            HStack(spacing: gap) {
                ForEach(Array(bars.suffix(count).enumerated()), id: \.offset) { _, v in
                    Capsule().fill(color).frame(width: barWidth, height: max(3, 3 + CGFloat(min(1, v * 1.4)) * (maxHeight - 3)))
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .trailing)
        }
        .frame(height: maxHeight)
        .accessibilityHidden(true)
    }
}

/// Chips that wrap onto the next line when the row is full.
struct AskFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? 300, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let r = arrange(bounds.width, subviews)
        for (i, f) in r.frames.enumerated() { subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: ProposedViewSize(f.size)) }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        var frames: [CGRect] = []
        for v in subviews {
            let s = v.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + s.width > width { x = 0; y += rowH + lineSpacing; rowH = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: s))
            x += s.width + spacing; rowH = max(rowH, s.height); maxX = max(maxX, x - spacing)
        }
        return (CGSize(width: maxX, height: y + rowH), frames)
    }
}
