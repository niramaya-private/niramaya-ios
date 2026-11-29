import SwiftUI

// Small building blocks of the Ask screen (Clinic Paper): plain text turns, numbered citation badges,
// an honest step list, source rows, a listen button. No mascot, no avatar, no looping animation.

/// What the assistant is doing right now. Drives the listening and thinking indicator and nothing else.
enum AskPhase: Equatable { case idle, listening, thinking, speaking, error }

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
            ("medic", "pills", "source.medicine"), ("dose", "pills", "source.medicine"), ("allerg", "exclamationmark.triangle", "source.allergy"),
            ("lab", "testtube.2", "source.lab"), ("prescription", "doc.text", "source.prescription"), ("rx", "doc.text", "source.prescription"),
            ("consult", "stethoscope", "source.consult"), ("visit", "stethoscope", "source.visit_note"), ("appoint", "calendar", "source.appointment"),
            ("vital", "heart.text.square", "source.vital"), ("condition", "cross.case", "source.condition"), ("profile", "person", "source.profile"),
            ("safety", "checkmark.shield", "source.safety"), ("care", "list.clipboard", "source.care_plan"),
        ]
        if let p = pairs.first(where: { t.contains($0.0) }) { return (p.1, L.t(p.2)) }
        return ("doc.text", type.replacingOccurrences(of: "_", with: " ").capitalized)
    }
}

/// A flat accent disc with the number of a source. Used on the source rows and in the source sheet.
struct CiteBadge: View {
    let n: Int
    var size: CGFloat = 20
    var body: some View {
        Text(verbatim: "\(n)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(NirColor.onAccent)
            .frame(width: size, height: size).background(NirColor.accent, in: Circle())
            .accessibilityHidden(true)
    }
}

/// The question: right aligned in a pine bubble. A voice question carries a Draft chip until it is sent: it is a machine transcript.
struct AskUserBubble: View {
    let turn: AskTurn
    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text(verbatim: turn.question).font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.stageInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(NirColor.pine, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 5, topTrailingRadius: 18, style: .continuous))
                .textSelection(.enabled)
            HStack(spacing: 6) {
                if turn.viaVoice { StateChip(.draft, "ask.transcript_draft") }
                Text(verbatim: Fmt.time(turn.createdAt)).font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 56)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: L.t("ask.you") + ": " + turn.question))
    }
}

/// The small ink label above everything the assistant says.
struct AskAssistantLabel: View {
    var body: some View {
        Text(verbatim: "Nirmaya").font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A bordered panel for states that must read as serious (refusal, error): white, hairline, 12 radius.
struct AskPanel<Content: View>: View {
    var stroke: Color = NirColor.line
    var fill: Color = NirColor.surface
    var lineWidth: CGFloat = 1
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(stroke, lineWidth: lineWidth))
    }
}

/// The steps the API reported, in order, exactly as they came. While working: finished steps get a check, the
/// current one a spinner (a static dot under Reduce Motion). Once done: one line that opens the list.
struct AskSteps: View {
    let steps: [AskStep]
    let running: Bool
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    /// Before the first step event arrives the assistant is only starting: say so, do not invent a step.
    private var shown: [AskStep] { steps }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if running {
                VStack(alignment: .leading, spacing: 8) {
                    if shown.isEmpty { row(AskStep(id: "plan")) }
                    ForEach(shown) { row($0) }
                }
                .accessibilityElement(children: .contain)
            } else if !steps.isEmpty {
                Button { Haptic.selection(); open.toggle() } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: L.t("ask.steps.done", steps.count)).font(.ui(13, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(NirColor.dim2)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text(open ? "ask.steps.hide" : "ask.steps.show"))
                .accessibilityIdentifier("steps-toggle")
                if open {
                    VStack(alignment: .leading, spacing: 8) { ForEach(steps) { row($0) } }.padding(.bottom, 6)
                }
            }
        }
        .accessibilityIdentifier("steps")
    }

    private func row(_ st: AskStep) -> some View {
        HStack(spacing: 10) {
            ZStack {
                if st.done {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.accent)
                } else if reduce {
                    Image(systemName: "ellipsis").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.dim2)
                } else {
                    ProgressView().controlSize(.mini).tint(NirColor.dim2)
                }
            }
            .frame(width: 18, height: 18).accessibilityHidden(true)
            Text(verbatim: L.t("ask.step." + st.id)).font(.ui(14, st.done ? .ui : .uiMedium, relativeTo: .subheadline))
                .foregroundStyle(st.done ? NirColor.dim2 : NirColor.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(st.done ? "ask.step.finished" : "ask.step.working"))
    }
}

/// One source under an answer: number, kind and the first line of the supporting text. Opens the sheet with the exact text.
struct AskSourceRow: View {
    let n: Int
    let cite: AskCite
    let action: () -> Void
    var body: some View {
        let k = AskFmt.kind(cite.sourceType)
        Button { Haptic.selection(); action() } label: {
            HStack(alignment: .top, spacing: 10) {
                CiteBadge(n: n).padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Image(systemName: k.icon).font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                        Text(verbatim: k.label).font(.ui(13, .uiStrong, relativeTo: .footnote)).lineLimit(1)
                    }
                    .foregroundStyle(NirColor.ink)
                    if !cite.text.isEmpty {
                        Text(verbatim: cite.text).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                            .lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 4)
                Chevron().padding(.top, 3)
            }
            .padding(.vertical, 10).frame(minHeight: 48, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: L.t("source.label") + " \(n): " + k.label))
        .accessibilityValue(Text(verbatim: cite.text))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("source-\(n)")
    }
}

/// Listen and Stop in one quiet button. While it reads, a thin bar under the label shows how far it is.
struct AskListenButton: View {
    let playing: Bool
    let progress: Double
    let action: () -> Void
    var body: some View {
        Button { Haptic.light(); action() } label: {
            HStack(spacing: 6) {
                Image(systemName: playing ? "stop.fill" : "speaker.wave.2").font(.system(size: 12, weight: .semibold))
                Text(playing ? "ask.stop_listening" : "ask.listen").lineLimit(1)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.kit(.quiet))
        .overlay(alignment: .bottom) {
            if playing {
                GeometryReader { g in Rectangle().fill(NirColor.accent).frame(width: g.size.width * max(0.04, progress), height: 2) }
                    .frame(height: 2).padding(.horizontal, 12).offset(y: -6)
            }
        }
        .accessibilityIdentifier("listen")
    }
}

/// Day header between turns: plain text.
struct AskDayHeader: View {
    let date: Date
    var body: some View {
        Text(verbatim: AskFmt.day(date)).font(.ui(12.5, .uiMedium, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Thin vertical bars, newest on the right, driven by the real level.
struct AskWaveform: View {
    let bars: [Double]
    var color: Color = NirColor.ink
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
