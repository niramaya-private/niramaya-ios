import SwiftUI

/// The listening indicator: a plain bar above the composer with cancel, the live level, the timer, pause and send.
/// Only the real microphone level moves it, nothing loops.
struct AskVoicePill: View {
    let vm: AskVM

    var body: some View {
        HStack(spacing: 4) {
            round("xmark", "ask.voice.cancel", ink: NirColor.ink) { Task { await vm.finishRecording(cancel: true) } }
                .accessibilityIdentifier("voice-cancel")
            AskWaveform(bars: vm.paused ? Array(repeating: 0, count: 40) : vm.bars, color: NirColor.ink, maxHeight: 24)
                .frame(maxWidth: .infinity)
            Text(verbatim: AskFmt.clock(vm.recordSeconds)).font(.figure(13)).foregroundStyle(NirColor.dim2).frame(minWidth: 34, alignment: .trailing)
                .accessibilityLabel(Text(verbatim: L.t("ask.listening") + " " + AskFmt.clock(vm.recordSeconds)))
            round(vm.paused ? "play.fill" : "pause.fill", vm.paused ? "ask.voice.resume" : "ask.voice.pause", ink: NirColor.ink) { vm.togglePause() }
                .accessibilityIdentifier("voice-pause")
            Button { Task { await vm.finishRecording(cancel: false) } } label: {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(NirColor.onAccent)
                    .frame(width: 36, height: 36).background(NirColor.accent, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.kitPress).accessibilityLabel(Text("ask.voice.send")).accessibilityIdentifier("voice-send")
        }
        .padding(.horizontal, 4).frame(minHeight: 52)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(NirColor.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    private func round(_ icon: String, _ label: LocalizedStringKey, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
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
                .font(.ui(16)).foregroundStyle(NirColor.ink).tint(NirColor.accent).focused(focus).submitLabel(.send).onSubmit { send() }
                .onChange(of: text) { _, _ in typing() }
                .disabled(offline || vm.recording)
                .accessibilityLabel(Text("assistant.placeholder")).accessibilityIdentifier("ask-field")
            mic
            trailing
        }
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 4).frame(minHeight: 52)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(focus.wrappedValue ? NirColor.accent : NirColor.line, lineWidth: focus.wrappedValue ? 1.5 : 1))
        .opacity(offline ? 0.6 : 1)
        .onChange(of: vm.recording) { _, on in if !on { toggled = false; pressStart = nil } }
        .animation(.nirSpring(duration: 0.3, bounce: 0.3), value: canSend)
    }

    private var languageMenu: some View {
        Menu {
            Picker(selection: Binding(get: { vm.language }, set: { vm.language = $0; Haptic.selection() })) {
                ForEach(AskLanguage.options, id: \.code) { o in Text(verbatim: o.name).tag(o.code) }
            } label: { Text("ask.lang.title") }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe").font(.system(size: 13, weight: .regular))
                Text(verbatim: AskLanguage.short(vm.language)).font(.ui(12.5, .uiStrong, relativeTo: .caption)).lineLimit(1)
            }
            .foregroundStyle(NirColor.dim2).padding(.horizontal, 6)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(vm.recording)
        .accessibilityLabel(Text("ask.lang.title")).accessibilityValue(Text(verbatim: AskLanguage.options.first { $0.code == vm.language }?.name ?? ""))
        .accessibilityIdentifier("ask-language")
    }

    @ViewBuilder private var trailing: some View {
        if canSend && !vm.recording {
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(NirColor.onAccent)
                    .frame(width: 36, height: 36).background(NirColor.accent, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.kitPress).disabled(vm.busy || offline)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .accessibilityLabel(Text("assistant.send")).accessibilityIdentifier("send-question")
        } else {
            Button(action: voiceMode) {
                Image(systemName: "waveform").font(.system(size: 15, weight: .semibold)).foregroundStyle(NirColor.onAccent)
                    .frame(width: 36, height: 36).background(NirColor.accent, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.kitPress).disabled(vm.busy || vm.recording || offline).opacity(vm.recording ? 0.35 : 1)
            .accessibilityLabel(Text("ask.voicemode.open")).accessibilityIdentifier("ask-voice-mode-button")
        }
    }

    /// Hold to talk, let go to send, slide away to cancel. A short tap opens the pill: tick to send, cross to cancel.
    private var mic: some View {
        ZStack {
            Image(systemName: vm.recording ? "mic.fill" : "mic").font(.system(size: 17, weight: .regular)).foregroundStyle(vm.recording ? NirColor.accent : NirColor.ink)
        }
        .frame(width: 44, height: 44).contentShape(Rectangle())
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
