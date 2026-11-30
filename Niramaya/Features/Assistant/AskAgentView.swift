import SwiftUI

/// Keeps one synthetic voice between frames, for the phone's own voice (it has no level meter).
private final class SyntheticVoiceBox { var voice = NirSyntheticVoice() }

/// The default Ask screen: a full screen mascot that listens, thinks, speaks and reacts. A greeting and a status line, one big
/// microphone (tap to talk, then it listens, answers aloud and listens again), a keyboard button and a chat button.
/// The answer appears under the mascot in a card while it is spoken. The mascot is decorative: the status line carries the meaning.
struct AskAgentView: View {
    @Environment(AppState.self) private var app
    @Environment(Session.self) private var session
    @Environment(ProfileStore.self) private var profile
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var dynType
    let vm: AskVM
    let context: AskContext
    var openChat: () -> Void
    /// The chat sheet is open over this screen: the mascot stops drawing until it closes.
    var covered = false

    @State private var mascot = NirMascotEngine()
    @State private var synth = SyntheticVoiceBox()
    @State private var typing = false
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var asleep = false
    @State private var source: (cite: AskCite, n: Int)?

    private var firstName: String? { (profile.profile?.name ?? session.user?.name)?.split(separator: " ").first.map(String.init) }
    /// The newest turn is the one on screen. A question still being answered shows no card yet: the status line says what is happening.
    private var turn: AskTurn? { vm.turns.last.flatMap { $0.outcome == .streaming || $0.outcome == .emergency ? nil : $0 } }
    private var listening: Bool { vm.recording && !vm.paused }
    private var big: Bool { !dynType.isAccessibilitySize }

    // MARK: body

    var body: some View {
        ZStack {
            NirColor.background.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                stage
                controls
            }
        }
        .animation(reduce ? nil : .easeOut(duration: 0.22), value: turn?.id)
        .animation(reduce ? nil : .easeOut(duration: 0.22), value: typing)
        .sheet(isPresented: Binding(get: { source != nil }, set: { if !$0 { source = nil } })) {
            if let s = source { AskSourceSheet(cite: s.cite, n: s.n) { tab in source = nil; app.showAsk = false; app.tab = tab } }
        }
        .task {
            #if DEBUG
            if Launch.value("-askdemo") == "sleeping" { mascot.sleepNow() }
            if let t = Launch.value("-asktype") { text = t; typing = true; focused = true }
            #endif
            Task { try? await Task.sleep(for: .milliseconds(450)); await vm.greet() }
            while !Task.isCancelled {
                asleep = mascot.asleep && vm.phase == .idle && !vm.recording && !typing
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        .onDisappear { vm.greeted = false }
        .onChange(of: text) { _, _ in if typing { mascot.keystroke() } }
        .onChange(of: focused) { _, f in if !f && text.trimmingCharacters(in: .whitespaces).isEmpty { typing = false } }
    }

    // MARK: top

    private var topBar: some View {
        HStack(spacing: 0) {
            languageMenu
            Spacer(minLength: 0)
            iconButton(vm.readAloud ? "speaker.wave.2.fill" : "speaker.slash", vm.readAloud ? "ask.readaloud.on" : "ask.readaloud.off", id: "ask-readaloud") { Haptic.selection(); vm.readAloud.toggle() }
            iconButton("xmark", "common.close", id: "ask-close") { app.showAsk = false }
        }
        .padding(.horizontal, KitLayout.gutter - 8).frame(height: 56).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func iconButton(_ icon: String, _ label: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .regular)).foregroundStyle(NirColor.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.kitPress).accessibilityLabel(Text(label)).accessibilityIdentifier(id)
    }

    private var languageMenu: some View {
        Menu {
            Picker(selection: Binding(get: { vm.language }, set: { vm.language = $0; Haptic.selection() })) {
                ForEach(AskLanguage.options, id: \.code) { o in Text(verbatim: o.name).tag(o.code) }
            } label: { Text("ask.lang.title") }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "globe").font(.system(size: 15, weight: .regular))
                Text(verbatim: AskLanguage.short(vm.language)).font(.ui(13.5, .uiStrong, relativeTo: .caption)).lineLimit(1)
            }
            .foregroundStyle(NirColor.dim2).padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(vm.recording)
        .accessibilityLabel(Text("ask.lang.title")).accessibilityValue(Text(verbatim: AskLanguage.options.first { $0.code == vm.language }?.name ?? ""))
        .accessibilityIdentifier("ask-language")
    }

    // MARK: the mascot, the words and the answer

    private var stage: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 10) {
                    mascotView
                    words
                    if let turn { answer(turn).transition(.opacity.combined(with: .offset(y: reduce ? 0 : 10))) }
                }
                .padding(.horizontal, KitLayout.gutter).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        }
    }

    /// 170 pt wide when there is nothing else on screen, smaller once an answer needs the room. Scaled, so the change is a transform.
    private var mascotView: some View {
        let compact = turn != nil || typing || !big
        let k: CGFloat = !big ? 0.5 : (compact ? 0.62 : 1)
        return NirMascotView(size: 170, engine: mascot, covered: covered) { mascotInput() }
            .scaleEffect(k)
            .frame(width: 170 * 1.72 * k, height: 170 * 1.72 * k * 0.9)
            .animation(reduce ? nil : .nirSpring(duration: 0.4, bounce: 0.15), value: compact)
    }

    private func mascotInput() -> NirMascotInput {
        let now = Date().timeIntervalSinceReferenceDate
        var level = vm.level
        if vm.phase == .speaking, vm.syntheticVoice { level = synth.voice.level(at: now) }
        #if DEBUG
        if Launch.has("-askdemo"), vm.recording { level = NirSyntheticVoice.mic(at: now) }
        #endif
        let phase: AskPhase = app.offline ? .error : (vm.recording ? .listening : vm.phase)
        let micDenied = vm.phase == .error && vm.turns.last?.question.isEmpty == true && vm.turns.last?.message == L.t("voice.no_permission")
        return NirMascotInput.from(phase, level: level, muted: vm.paused, typing: typing && focused, micUnavailable: micDenied)
    }

    private var status: LocalizedStringKey {
        if app.offline { return "ask.state.offline" }
        if typing && focused { return "ask.agent.typing" }
        if vm.paused { return "ask.paused" }
        if vm.recording { return "ask.agent.listening" }
        if vm.transcribing { return "ask.state.transcribing" }
        switch vm.phase {
        case .thinking: return "ask.thinking"
        case .speaking: return "ask.speaking"
        case .listening: return "ask.agent.listening"
        default: return asleep ? "ask.agent.sleeping" : "ask.agent.ready"
        }
    }

    private var words: some View {
        VStack(spacing: 8) {
            if vm.turns.isEmpty && !listening && vm.phase == .idle {
                Group {
                    if let n = firstName, !n.isEmpty { Text(verbatim: L.t("ask.agent.greeting", n)) } else { Text("ask.agent.greeting.noname") }
                }
                .font(.ui(26, .uiStrong, relativeTo: .title)).tracking(-0.3).foregroundStyle(NirColor.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 6) {
                Circle().fill(app.offline ? NirColor.dim : (vm.phase == .idle && !vm.recording ? NirColor.accent : NirColor.saffron)).frame(width: 7, height: 7).accessibilityHidden(true)
                Text(status).font(.ui(15.5, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("ask-state")
            if vm.voiceMode || (vm.speaking && !vm.voiceMode) { endButton }
        }
    }

    private var endButton: some View {
        Button {
            Haptic.rigid()
            if vm.voiceMode { vm.exitVoiceMode() } else { vm.stopSpeaking() }
        } label: {
            Label(vm.voiceMode ? "ask.voicemode.end" : "ask.stop_listening", systemImage: "stop.fill").font(.ui(14, .uiStrong, relativeTo: .footnote))
                .foregroundStyle(NirColor.ink).padding(.horizontal, 14).frame(minHeight: 36).background(NirColor.wash, in: Capsule())
                .frame(minHeight: 44).contentShape(Capsule())
        }
        .buttonStyle(.kitPress).accessibilityIdentifier("agent-end")
    }

    @ViewBuilder private func answer(_ t: AskTurn) -> some View {
        switch t.outcome {
        case .answer, .smalltalk:
            let order = t.citeOrder
            VStack(alignment: .leading, spacing: 12) {
                BlurRevealText(text: t.outcome == .smalltalk ? (t.message ?? "") : t.spokenText, alignment: .leading, spacing: vm.speaking ? 0.2 : 0.06)
                    .id(t.id).frame(maxWidth: .infinity, alignment: .leading)
                if t.outcome == .answer {
                    HStack(spacing: 6) {
                        if t.draft == true { StateChip(.draft, "ask.draft_chip") } else if !order.isEmpty { StateChip(.confirmed, "ask.confirmed_chip") }
                        if t.hasEnglish { TagChip(text: Text("ask.translated"), icon: "character.bubble") }
                    }
                    if !order.isEmpty { AskCiteChips(order: order, cites: t.cites) { c, n in source = (c, n) } }
                }
                if let n = t.notice { Notice(verbatim: n) }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).nirLayered(radius: 20)
            .accessibilityElement(children: .contain).accessibilityIdentifier("agent-answer")
        case .refusal:
            AskRefusalCard(turn: t, onRephrase: { q in text = q; typing = true; focused = true }, onOpenRecords: { app.showAsk = false; app.tab = 2 })
        case .error:
            AskErrorCard(turn: t, offline: app.offline) { Task { await vm.retry(t) } }
        default: EmptyView()
        }
    }

    // MARK: controls

    private var controls: some View {
        VStack(spacing: 8) {
            if typing { composer.transition(.opacity) } else { buttons.transition(.opacity) }
        }
        .padding(.horizontal, KitLayout.gutter).padding(.top, 8).padding(.bottom, 12)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var buttons: some View {
        HStack(spacing: 30) {
            sideButton("keyboard", "ask.agent.keyboard", id: "agent-keyboard") {
                Haptic.selection(); vm.stopSpeaking(); typing = true; focused = true
            }
            mic
            sideButton("text.bubble", "ask.agent.chat", id: "agent-chat") { Haptic.selection(); focused = false; openChat() }
        }
        .frame(maxWidth: .infinity)
    }

    private func sideButton(_ icon: String, _ label: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19, weight: .regular)).foregroundStyle(NirColor.ink)
                .frame(width: 56, height: 56).background(NirColor.surface, in: Circle()).overlay(Circle().strokeBorder(NirColor.line, lineWidth: 1))
                .frame(width: 60, height: 60).contentShape(Circle())
        }
        .buttonStyle(.kitPress).accessibilityLabel(Text(label)).accessibilityIdentifier(id)
    }

    private var micLabel: LocalizedStringKey {
        if listening { return "ask.agent.mic.send" }
        if vm.speaking { return "ask.agent.mic.interrupt" }
        return "ask.agent.mic.start"
    }

    private var mic: some View {
        Button {
            Haptic.light()
            if listening { Task { await vm.finishRecording(cancel: false) } }
            else { Task { await vm.enterVoiceMode() } }
        } label: {
            ZStack {
                if listening && !reduce {
                    Circle().fill(NirColor.accent.opacity(0.16)).frame(width: 88, height: 88).scaleEffect(1 + 0.35 * vm.level)
                        .animation(.easeOut(duration: 0.12), value: vm.level)
                }
                Circle().fill(NirColor.accent).frame(width: 84, height: 84)
                if vm.busy && !vm.speaking { ProgressView().tint(NirColor.onAccent) }
                else { Image(systemName: listening ? "arrow.up" : "mic.fill").font(.system(size: 30, weight: .semibold)).foregroundStyle(NirColor.onAccent) }
            }
            .frame(width: 104, height: 104).contentShape(Circle())
        }
        .buttonStyle(.kitPress)
        .disabled(app.offline || (vm.busy && !vm.speaking && !listening))
        .opacity(app.offline ? 0.5 : 1)
        .accessibilityLabel(Text(micLabel)).accessibilityIdentifier("agent-mic")
    }

    private var canSend: Bool { text.trimmingCharacters(in: .whitespaces).count >= 2 }

    private var composer: some View {
        HStack(spacing: 6) {
            TextField("", text: $text, prompt: Text("assistant.placeholder").foregroundStyle(NirColor.dim), axis: .vertical).lineLimit(1...4)
                .font(.ui(16)).foregroundStyle(NirColor.ink).tint(NirColor.accent).focused($focused).submitLabel(.send).onSubmit(send)
                .padding(.leading, 12).disabled(app.offline)
                .accessibilityLabel(Text("assistant.placeholder")).accessibilityIdentifier("ask-field")
            Button(action: send) {
                Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(canSend ? NirColor.onAccent : NirColor.dim2)
                    .frame(width: 36, height: 36).background(canSend ? NirColor.accent : NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.kitPress).disabled(!canSend || vm.busy || app.offline)
            .accessibilityLabel(Text("assistant.send")).accessibilityIdentifier("send-question")
            Button { Haptic.selection(); text = ""; focused = false; typing = false } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.dim2).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.kitPress).accessibilityLabel(Text("common.close")).accessibilityIdentifier("agent-typing-close")
        }
        .padding(.vertical, 4).padding(.trailing, 2).frame(minHeight: 52)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(focused ? NirColor.accent : NirColor.line, lineWidth: focused ? 1.5 : 1))
    }

    private func send() {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, !vm.busy else { return }
        text = ""; focused = false; typing = false
        mascot.sent()
        Task { await vm.ask(q) }
    }
}
