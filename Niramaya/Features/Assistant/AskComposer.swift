import SwiftUI

/// The dark pill that floats above the composer while the microphone is open: cancel, the live waveform, pause, send.
struct AskVoicePill: View {
    let vm: AskVM
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        HStack(spacing: 8) {
            round("xmark", "ask.voice.cancel", fill: Color.white.opacity(0.14), ink: NirColor.stageInk) { Task { await vm.finishRecording(cancel: true) } }
                .accessibilityIdentifier("voice-cancel")
            AskWaveform(bars: vm.paused ? Array(repeating: 0, count: 40) : vm.bars, color: .white, maxHeight: 26)
                .frame(maxWidth: .infinity)
            Text(verbatim: AskFmt.clock(vm.recordSeconds)).font(.figure(13)).foregroundStyle(NirColor.stageDim).frame(minWidth: 34, alignment: .trailing)
            round(vm.paused ? "play.fill" : "pause.fill", vm.paused ? "ask.voice.resume" : "ask.voice.pause", fill: Color.white.opacity(0.14), ink: NirColor.stageInk) { vm.togglePause() }
                .accessibilityIdentifier("voice-pause")
            round("checkmark", "ask.voice.send", fill: NirColor.mint, ink: NirColor.onField) { Task { await vm.finishRecording(cancel: false) } }
                .accessibilityIdentifier("voice-send")
        }
        .padding(.horizontal, 8).frame(height: 52)
        .background(NirColor.stage, in: Capsule())
        .accessibilityElement(children: .contain)
    }

    private func round(_ icon: String, _ label: LocalizedStringKey, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 13, weight: .bold)).foregroundStyle(ink)
                .frame(width: 36, height: 36).background(fill, in: Circle())
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.kitPress).accessibilityLabel(Text(label))
    }
}

/// The floating composer: language, text, mic, and send (or the hands free voice mode while the field is empty).
struct AskComposer: View {
    let vm: AskVM
    @Binding var text: String
    let offline: Bool
    var focus: FocusState<Bool>.Binding
    var typing: () -> Void
    var send: () -> Void
    var voiceMode: () -> Void
    @State private var pressStart: Date?
    @State private var toggled = false

    private var canSend: Bool { text.trimmingCharacters(in: .whitespaces).count >= 2 }

    var body: some View {
        HStack(spacing: 6) {
            languageMenu
            TextField("", text: $text, prompt: Text("assistant.placeholder").foregroundStyle(NirColor.dim), axis: .vertical).lineLimit(1...4)
                .font(.ui(16)).foregroundStyle(NirColor.ink).tint(NirColor.pine).focused(focus).submitLabel(.send).onSubmit { send() }
                .onChange(of: text) { _, _ in typing() }
                .disabled(offline || vm.recording)
                .accessibilityLabel(Text("assistant.placeholder")).accessibilityIdentifier("ask-field")
            mic
            trailing
        }
        .padding(.leading, 8).padding(.trailing, 6).padding(.vertical, 6).frame(minHeight: 56)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(focus.wrappedValue ? NirColor.pine : NirColor.line, lineWidth: focus.wrappedValue ? 1.5 : 1))
        .opacity(offline ? 0.6 : 1)
        .onChange(of: vm.recording) { _, on in if !on { toggled = false; pressStart = nil } }
    }

    private var languageMenu: some View {
        Menu {
            Picker(selection: Binding(get: { vm.language }, set: { vm.language = $0; Haptic.selection() })) {
                ForEach(AskLanguage.options, id: \.code) { o in Text(verbatim: o.name).tag(o.code) }
            } label: { Text("ask.lang.title") }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe").font(.system(size: 12, weight: .semibold))
                Text(verbatim: AskLanguage.short(vm.language)).font(.ui(12.5, .uiStrong, relativeTo: .caption)).lineLimit(1)
            }
            .foregroundStyle(NirColor.pine).padding(.horizontal, 10).frame(height: 32).background(NirColor.wash, in: Capsule())
            .frame(minHeight: 44).contentShape(Capsule())
        }
        .disabled(vm.recording)
        .accessibilityLabel(Text("ask.lang.title")).accessibilityValue(Text(verbatim: AskLanguage.options.first { $0.code == vm.language }?.name ?? ""))
        .accessibilityIdentifier("ask-language")
    }

    @ViewBuilder private var trailing: some View {
        if canSend && !vm.recording {
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(NirColor.background)
                    .frame(width: 40, height: 40).background(NirColor.pine, in: Circle())
            }
            .buttonStyle(.kitPress).disabled(vm.busy || offline)
            .accessibilityLabel(Text("assistant.send")).accessibilityIdentifier("send-question")
        } else {
            Button(action: voiceMode) {
                Image(systemName: "waveform").font(.system(size: 15, weight: .bold)).foregroundStyle(NirColor.mint)
                    .frame(width: 40, height: 40).background(NirColor.pine, in: Circle())
            }
            .buttonStyle(.kitPress).disabled(vm.busy || vm.recording || offline).opacity(vm.recording ? 0.35 : 1)
            .accessibilityLabel(Text("ask.voicemode.open")).accessibilityIdentifier("ask-voice-mode-button")
        }
    }

    /// Hold to talk, let go to send, slide away to cancel. A short tap opens the pill: tick to send, cross to cancel.
    private var mic: some View {
        ZStack {
            Circle().fill(vm.recording ? NirColor.mint : NirColor.wash).frame(width: 40, height: 40)
            Image(systemName: vm.recording ? "mic.fill" : "mic").font(.system(size: 16, weight: .semibold)).foregroundStyle(vm.recording ? NirColor.onField : NirColor.pine)
        }
        .frame(width: 44, height: 44).contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !offline else { return }
                if pressStart == nil {
                    pressStart = Date()
                    if vm.recording && toggled { return }
                    Task { await vm.startRecording() }
                }
            }
            .onEnded { v in
                guard !offline else { pressStart = nil; return }
                let held = Date().timeIntervalSince(pressStart ?? Date()); pressStart = nil
                let away = hypot(v.translation.width, v.translation.height) > 90
                if vm.recording && toggled { toggled = false; Task { await vm.finishRecording(cancel: away) }; return }
                if held < 0.3 && !away { toggled = true; return }
                Task { await vm.finishRecording(cancel: away) }
            })
        .accessibilityLabel(Text(vm.recording ? "voice.stop" : "voice.hold"))
        .accessibilityHint(Text("voice.hint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { Task { if vm.recording { await vm.finishRecording(cancel: false) } else { await vm.startRecording() } } }
        .accessibilityIdentifier("mic")
    }
}
