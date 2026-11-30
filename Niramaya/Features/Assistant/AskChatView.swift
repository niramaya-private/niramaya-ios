import SwiftUI

/// The conversation: History, the title, Close on top, every question and answer in the middle, a floating composer at the bottom.
/// Opened from the mascot screen as a sheet, for anyone who wants to read it.
struct AskChatView: View {
    @Environment(AppState.self) private var app
    @Environment(Session.self) private var session
    @Environment(ProfileStore.self) private var profile
    @Environment(\.accessibilityReduceMotion) private var reduce
    let vm: AskVM
    let context: AskContext
    var close: () -> Void
    /// Closes the chat and starts the hands free voice loop on the mascot screen.
    var voice: () -> Void
    var debugSheet: String?
    @State var text = ""
    @FocusState private var focused: Bool
    @State var source: (cite: AskCite, n: Int)?
    @State var showHistory = false

    private var started: Bool { !vm.turns.isEmpty }
    private var firstName: String? { (profile.profile?.name ?? session.user?.name)?.split(separator: " ").first.map(String.init) }

    var body: some View {
        ZStack {
            NirColor.background.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            if !started { empty } else { conversation }
                            Color.clear.frame(height: 1).id("bottom")
                        }
                        .padding(.horizontal, KitLayout.gutter).padding(.top, 8).padding(.bottom, 16)
                        .containerRelativeFrame(.horizontal)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: vm.turns.last?.sentences.count) { _, _ in scrollDown(proxy) }
                    .onChange(of: vm.turns.last?.revealed) { _, _ in scrollDown(proxy) }
                    .onChange(of: vm.turns.last?.outcome) { _, _ in scrollDown(proxy) }
                    .onChange(of: vm.turns.last?.steps.count) { _, _ in scrollDown(proxy) }
                    .onChange(of: vm.turns.count) { _, _ in scrollDown(proxy) }
                }
                bottom
            }
        }
        .animation(reduce ? nil : .easeOut(duration: 0.18), value: vm.recording)
        .animation(reduce ? nil : .easeOut(duration: 0.18), value: vm.speaking)
        .sheet(isPresented: Binding(get: { source != nil }, set: { if !$0 { source = nil } })) {
            if let s = source {
                AskSourceSheet(cite: s.cite, n: s.n) { tab in source = nil; app.showAsk = false; app.tab = tab }
            }
        }
        .sheet(isPresented: $showHistory) {
            AskHistoryView(history: AskHistory.shared) { c in vm.open(c) } newChat: { vm.newConversation() }
        }
        .task {
            #if DEBUG
            if debugSheet == "history" { AskHistory.shared.seed(AskDemo.history()); showHistory = true }
            if debugSheet == "historyreal" { showHistory = true }
            if debugSheet == "source" { source = (AskDemo.meds, 1) }
            #endif
        }
    }

    private func scrollDown(_ proxy: ScrollViewProxy) {
        proxy.scrollTo("bottom")
    }

    // MARK: top

    private var stateLine: LocalizedStringKey {
        if app.offline { return "ask.state.offline" }
        if vm.transcribing { return "ask.state.transcribing" }
        switch vm.phase {
        case .thinking: return "ask.state.thinking"
        case .speaking: return "ask.state.speaking"
        case .listening: return "ask.state.listening"
        default: return "ask.state.online"
        }
    }

    @Environment(\.dynamicTypeSize) private var dynType

    private var topBar: some View {
        HStack(spacing: 0) {
            iconButton("clock.arrow.circlepath", "ask.history", id: "ask-history") { focused = false; showHistory = true }
            HStack(spacing: 10) {
                if !dynType.isAccessibilitySize { NirmayaAvatar(size: 34, phase: vm.recording ? .listening : vm.phase, level: vm.level) }
                VStack(alignment: .leading, spacing: 1) {
                    Text("ask.eyebrow").font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink).lineLimit(1).minimumScaleFactor(dynType.isAccessibilitySize ? 0.45 : 0.7).accessibilityAddTraits(.isHeader)
                    if !dynType.isAccessibilitySize { HStack(spacing: 5) {
                        Circle().fill(app.offline ? NirColor.dim : (vm.phase == .idle ? NirColor.accent : NirColor.saffron)).frame(width: 6, height: 6)
                        Text(stateLine).font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine).accessibilityIdentifier("ask-state") }
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 4).accessibilityElement(children: .contain).accessibilityAddTraits(.isHeader)
            if started { iconButton("square.and.pencil", "ask.new", id: "ask-new") { Haptic.selection(); vm.newConversation() } }
            iconButton(vm.readAloud ? "speaker.wave.2.fill" : "speaker.slash", vm.readAloud ? "ask.readaloud.on" : "ask.readaloud.off", id: "ask-readaloud") { Haptic.selection(); vm.readAloud.toggle() }
            iconButton("chevron.down", "common.close", id: "ask-close") { close() }
        }
        .padding(.horizontal, KitLayout.gutter - 8).frame(height: 60).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .overlay(alignment: .bottom) { KitHairline() }
    }

    private func iconButton(_ icon: String, _ label: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .regular)).foregroundStyle(NirColor.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.kitPress).accessibilityLabel(Text(label)).accessibilityIdentifier(id)
    }

    // MARK: middle

    private var empty: some View {
        AskEmpty(name: firstName, offline: app.offline, context: context) { q in Task { await vm.ask(q) } }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach(Array(vm.turns.enumerated()), id: \.element.id) { i, t in
                VStack(alignment: .leading, spacing: 20) {
                    if i == 0 || !Calendar.current.isDate(t.createdAt, inSameDayAs: vm.turns[i - 1].createdAt) { AskDayHeader(date: t.createdAt) }
                    AskTurnView(turn: t, live: i == vm.turns.count - 1, vm: vm, offline: app.offline,
                                onSource: { c, n in focused = false; source = (c, n) },
                                onRephrase: { q in text = q; focused = true },
                                onOpenRecords: { app.showAsk = false; app.tab = 2 })
                }
            }
        }
    }

    // MARK: bottom

    private var bottom: some View {
        VStack(spacing: 8) {
            if vm.recording { AskVoicePill(vm: vm).transition(.opacity) }
            else if vm.speaking { AskSpeakingBar(vm: vm).transition(.opacity) }
            else if started && !vm.busy && !app.offline && !context.suggestions.filter { s in !vm.turns.contains { $0.question == L.t(s.key) } }.isEmpty && !focused { AskSuggestionChips(items: context.suggestions.filter { s in !vm.turns.contains { $0.question == L.t(s.key) } }) { q in Task { await vm.ask(q) } }.transition(.opacity) }
            if app.offline && started { Notice("ask.offline.body", severity: .info) }
            AskComposer(vm: vm, text: $text, offline: app.offline, focus: $focused, typing: {}, send: send, voiceMode: voice)
        }
        .padding(.horizontal, KitLayout.gutter).padding(.top, 8).padding(.bottom, 8)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .background(NirColor.background)
    }

    private func send() {
        let q = text; text = ""; focused = false
        Task { await vm.ask(q) }
    }
}

