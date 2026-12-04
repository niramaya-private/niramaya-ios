import SwiftUI

/// Hands free: just the big mascot and the waveform. It listens, answers out loud, then listens again. Tap the mascot to interrupt, the square to end.
/// The words are one tap away for anyone who cannot hear the answer.
struct AskVoiceMode: View {
    let vm: AskVM
    let engine: NirmayaMascotEngine
    var close: () -> Void
    @State private var transcript = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var status: LocalizedStringKey {
        if vm.paused { return "ask.paused" }
        if vm.recording { return "ask.listening" }
        if vm.busy || vm.orb == .thinking { return "ask.thinking" }
        if vm.speaking { return "ask.speaking" }
        return "ask.voicemode.ready"
    }

    private var waveColor: Color { vm.speaking ? NirColor.pine2 : NirColor.pine }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { Haptic.light(); close() } label: {
                    Text("ask.voicemode.end").font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                        .padding(.horizontal, 16).frame(height: 36).overlay(Capsule().strokeBorder(NirColor.ink, lineWidth: 1))
                        .frame(minHeight: 44).contentShape(Capsule())
                }.buttonStyle(.kitPress).accessibilityIdentifier("voice-mode-end")
            }
            .padding(.horizontal, KitLayout.gutter).padding(.top, 8)

            Spacer(minLength: 8)
            Button {
                if vm.speaking { vm.stopSpeaking(); Task { await vm.enterVoiceMode() } }
            } label: {
                NirmayaMascotView(size: 150, engine: engine) {
                    OrbSignal(state: vm.orb, userLevel: vm.recording ? vm.level : 0, agentLevel: vm.speaking ? vm.level : 0)
                }
                .frame(width: 200, height: 260)
            }
            .buttonStyle(.plain).accessibilityHidden(true)

            AskWaveform(bars: vm.bars, color: waveColor, barWidth: 3, gap: 3, maxHeight: 56)
                .frame(maxWidth: 240).padding(.top, 4)
            Text(status).font(.display(26, relativeTo: .title2)).foregroundStyle(NirColor.ink).padding(.top, 18).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("voice-mode-status")
            Text(vm.speaking ? "ask.voicemode.interrupt" : "ask.voicemode.hint").font(.ui(14, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).padding(.top, 6)
            Spacer(minLength: 8)

            if transcript { transcriptCard.padding(.horizontal, KitLayout.gutter).transition(.opacity.combined(with: .move(edge: .bottom))) }

            VStack(spacing: 10) {
                Button { Haptic.selection(); withAnimation(reduce ? nil : .snappy(duration: 0.25)) { transcript.toggle() } } label: {
                    Label(transcript ? "ask.voicemode.hide_transcript" : "ask.voicemode.transcript", systemImage: "text.bubble")
                }.buttonStyle(.kit(.quiet)).accessibilityIdentifier("voice-mode-transcript")
                Button { Haptic.rigid(); close() } label: {
                    Image(systemName: "stop.fill").font(.system(size: 20)).foregroundStyle(NirColor.background).frame(width: 64, height: 64).background(NirColor.pine, in: Circle())
                }.buttonStyle(.kitPress).accessibilityLabel(Text("ask.voicemode.end")).accessibilityIdentifier("voice-mode-stop")
            }
            .padding(.top, 12).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(NirColor.background.ignoresSafeArea())
    }

    private var transcriptCard: some View {
        let t = vm.turns.last { !$0.question.isEmpty && $0.outcome != .streaming } ?? vm.turns.last
        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let t {
                    Text(verbatim: t.question).font(.ui(14.5, .uiMedium)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: t.spokenText).font(.ui(16)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                } else { Text("ask.voicemode.no_transcript").font(.ui(15)).foregroundStyle(NirColor.dim2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
        .frame(maxHeight: 170)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
        .accessibilityIdentifier("voice-mode-transcript-card")
    }
}
