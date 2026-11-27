import SwiftUI

/// Hands free: a status word, the live level and a timer. It listens, answers out loud, then listens again.
/// The words are one tap away for anyone who cannot hear the answer. No illustration, nothing animates by itself.
struct AskVoiceMode: View {
    let vm: AskVM
    var close: () -> Void
    @State private var transcript = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var status: LocalizedStringKey {
        if vm.paused { return "ask.paused" }
        if vm.recording { return "ask.listening" }
        if vm.busy || vm.phase == .thinking { return "ask.thinking" }
        if vm.speaking { return "ask.speaking" }
        return "ask.voicemode.ready"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            VStack(spacing: 20) {
                Text(status).font(.ui(30, .uiStrong, relativeTo: .title)).tracking(-0.4).foregroundStyle(NirColor.ink).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("voice-mode-status")
                AskWaveform(bars: vm.bars, color: vm.speaking ? NirColor.accent : NirColor.ink, barWidth: 3, gap: 3, maxHeight: 64)
                    .frame(maxWidth: 260)
                if vm.recording {
                    Text(verbatim: AskFmt.clock(vm.recordSeconds)).font(.figure(17, relativeTo: .body)).foregroundStyle(NirColor.dim2)
                }
                if vm.speaking {
                    Button { vm.stopSpeaking(); Task { await vm.enterVoiceMode() } } label: { Text("ask.voicemode.interrupt") }
                        .buttonStyle(.kit(.secondary)).accessibilityIdentifier("voice-mode-interrupt")
                }
            }
            .padding(.horizontal, KitLayout.gutter)
            Spacer(minLength: 8)

            if transcript { transcriptCard.padding(.horizontal, KitLayout.gutter).transition(.opacity) }

            VStack(spacing: 6) {
                Button { Haptic.selection(); withAnimation(reduce ? nil : .easeOut(duration: 0.18)) { transcript.toggle() } } label: {
                    Label(transcript ? "ask.voicemode.hide_transcript" : "ask.voicemode.transcript", systemImage: "text.bubble")
                }.buttonStyle(.kit(.quiet)).accessibilityIdentifier("voice-mode-transcript")
                Button { Haptic.rigid(); close() } label: {
                    Label("ask.voicemode.end", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("voice-mode-stop")
                    .padding(.horizontal, KitLayout.gutter)
            }
            .padding(.top, 12).padding(.bottom, 16)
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
