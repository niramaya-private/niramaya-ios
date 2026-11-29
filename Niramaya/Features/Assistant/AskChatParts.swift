import SwiftUI

// The chat pieces of Ask Nirmaya: the avatar, the typing dots, the step chip, source chips, suggestion chips and the speaking bar.
// Motion is transform and opacity only, and every loop stops under Reduce Motion.

/// Nirmaya's face: a mint disc, a saffron ring, two pine eyes. The state is the only thing that changes it.
struct NirmayaAvatar: View {
    var size: CGFloat = 36
    var phase: AskPhase = .idle
    var level: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var spin = false
    @State private var blink = false

    var body: some View {
        ZStack {
            Circle().fill(NirColor.mint)
            Circle().strokeBorder(NirColor.saffron, lineWidth: max(1.5, size * 0.065))
            if phase == .thinking {
                Circle().trim(from: 0, to: 0.22).stroke(NirColor.pine2, style: StrokeStyle(lineWidth: max(1.5, size * 0.065), lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(reduce ? nil : .linear(duration: 1.1).repeatForever(autoreverses: false), value: spin)
            }
            HStack(spacing: size * 0.2) {
                eye; eye
            }
            .offset(y: phase == .thinking ? -size * 0.07 : -size * 0.04)
            Capsule().fill(NirColor.pine)
                .frame(width: size * (phase == .speaking ? 0.26 : 0.2), height: size * (phase == .speaking ? 0.06 + 0.12 * level : 0.05))
                .offset(y: size * 0.2)
                .opacity(phase == .error ? 0 : 1)
        }
        .frame(width: size, height: size)
        .onAppear { spin = true }
        .accessibilityHidden(true)
    }

    private var eye: some View {
        Capsule().fill(NirColor.pine).frame(width: size * 0.09, height: size * (phase == .listening ? 0.2 : 0.15))
    }
}

/// Three quiet dots while the first words are on the way. Under Reduce Motion they stay still.
struct AskTyping: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var on = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { k in
                Circle().fill(NirColor.dim).frame(width: 6, height: 6)
                    .opacity(reduce ? 0.6 : (on ? 1 : 0.3)).offset(y: reduce ? 0 : (on ? -3 : 1))
                    .animation(reduce ? nil : .easeInOut(duration: 0.5).repeatForever().delay(Double(k) * 0.16), value: on)
            }
        }
        .padding(.vertical, 8).onAppear { on = true }
        .accessibilityLabel(Text("ask.thinking")).accessibilityIdentifier("typing")
    }
}

/// One line of what is happening, as a small capsule: "Checking your medicines". The API names the tool, the words are ours.
struct AskStepChip: View {
    let step: AskStep
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        HStack(spacing: 6) {
            if step.done { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(NirColor.accent) }
            else if reduce { Image(systemName: "ellipsis").font(.system(size: 10, weight: .bold)).foregroundStyle(NirColor.dim2) }
            else { ProgressView().controlSize(.mini).tint(NirColor.dim2) }
            Text(verbatim: L.t(AskRun.tools.contains(step.id) ? "ask.step.tool." + step.id : "ask.step.working_generic")).font(.ui(13, .uiMedium, relativeTo: .footnote))
                .foregroundStyle(step.done ? NirColor.dim2 : NirColor.ink).lineLimit(1)
        }
        .padding(.horizontal, 10).frame(minHeight: 28)
        .background(NirColor.wash, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(step.done ? "ask.step.finished" : "ask.step.working"))
    }
}

/// Quiet chips under an answer, one per source. Each opens the source sheet.
struct AskCiteChips: View {
    let order: [String]
    let cites: [String: AskCite]
    var open: (AskCite, Int) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(order.enumerated()), id: \.offset) { i, id in
                    if let c = cites[id] {
                        let k = AskFmt.kind(c.sourceType)
                        Button { Haptic.selection(); open(c, i + 1) } label: {
                            HStack(spacing: 5) {
                                CiteBadge(n: i + 1, size: 18)
                                Text(verbatim: k.label).font(.ui(12.5, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.ink).lineLimit(1)
                            }
                            .padding(.leading, 5).padding(.trailing, 10).frame(minHeight: 32)
                            .background(NirColor.wash, in: Capsule())
                            .frame(minHeight: 44).contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: L.t("source.label") + " \(i + 1): " + k.label)).accessibilityValue(Text(verbatim: c.text))
                        .accessibilityIdentifier("source-\(i + 1)")
                    }
                }
            }
        }
        .scrollClipDisabled()
    }
}

/// Questions to tap, drawn from what the record holds. Shown above the composer once a conversation has started.
struct AskSuggestionChips: View {
    let items: [(icon: String, key: String)]
    var send: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.key) { item in
                    Button { Haptic.selection(); send(L.t(item.key)) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.icon).font(.system(size: 12, weight: .regular)).foregroundStyle(NirColor.dim2)
                            Text(verbatim: L.t(item.key)).font(.ui(13.5, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.ink).lineLimit(1)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 36)
                        .background(NirColor.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(NirColor.line, lineWidth: 1))
                        .frame(minHeight: 44).contentShape(Capsule())
                    }
                    .buttonStyle(.kitPress).accessibilityIdentifier("chip-\(item.key)")
                }
            }
            .padding(.horizontal, KitLayout.gutter)
        }
        .padding(.horizontal, -KitLayout.gutter)
    }
}

/// While the voice reads an answer: the live level, a word and a Stop button. Tapping the microphone also stops it.
struct AskSpeakingBar: View {
    let vm: AskVM
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 13)).foregroundStyle(NirColor.accent).accessibilityHidden(true)
            AskWaveform(bars: vm.bars, color: NirColor.accent, barWidth: 2.5, gap: 2.5, maxHeight: 20).frame(maxWidth: .infinity)
            Button { Haptic.rigid(); vm.stopSpeaking() } label: {
                Label("ask.stop_listening", systemImage: "stop.fill").font(.ui(13.5, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.onAccent)
                    .padding(.horizontal, 12).frame(minHeight: 36).background(NirColor.accent, in: Capsule()).frame(minHeight: 44).contentShape(Capsule())
            }
            .buttonStyle(.kitPress).accessibilityIdentifier("speaking-stop")
        }
        .padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 48)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(NirColor.line, lineWidth: 1))
        .accessibilityElement(children: .contain).accessibilityIdentifier("speaking-bar")
    }
}
