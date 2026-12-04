import SwiftUI

/// Ask Nirmaya, full screen. A clean top (History, the title, Close), the conversation in the middle, a floating composer at the bottom.
struct AskView: View {
    @Environment(AppState.self) private var app
    @Environment(Session.self) private var session
    @Environment(ProfileStore.self) private var profile
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State var vm = AskVM()
    @State private var engine = NirmayaMascotEngine()
    @State private var context = AskContext()
    @State var text = ""
    @FocusState private var focused: Bool
    @State var source: (cite: AskCite, n: Int)?
    @State var showHistory = false

    /// Where the cited item lives: Medicines for a medicine or dose, Today for an appointment, Records for everything else.
    static func tab(for sourceType: String) -> Int? {
        let t = sourceType.lowercased()
        if t.contains("medic") || t.contains("dose") { return 1 }
        if t.contains("appoint") { return 0 }
        if t.contains("lab") || t.contains("visit") || t.contains("doc") || t.contains("care") || t.contains("rx") || t.contains("prescription") || t.contains("record") { return 2 }
        return nil
    }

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
                    .onChange(of: vm.turns.last?.steps.count) { _, _ in scrollDown(proxy) }
                    .onChange(of: vm.turns.count) { _, _ in scrollDown(proxy) }
                }
                bottom
            }
            if vm.voiceMode {
                AskVoiceMode(vm: vm, engine: engine) { vm.exitVoiceMode() }
                    .transition(.opacity)
            }
        }
        .animation(reduce ? nil : .easeOut(duration: 0.22), value: vm.voiceMode)
        .animation(reduce ? nil : .snappy(duration: 0.25), value: vm.recording)
        .sheet(isPresented: Binding(get: { source != nil }, set: { if !$0 { source = nil } })) {
            if let s = source {
                AskSourceSheet(cite: s.cite, n: s.n) { tab in source = nil; app.showAsk = false; app.tab = tab }
            }
        }
        .sheet(isPresented: $showHistory) {
            AskHistoryView(history: AskHistory.shared) { c in vm.open(c) } newChat: { vm.newConversation() }
        }
        .task {
            AskHistory.shared.load(for: session.user?.id)
            vm.bind { q in app.raiseEmergency(q, selfHarm: false) }
            await context.load()
            #if DEBUG
            await debugLaunch()
            #endif
        }
        .onChange(of: app.askPrefill) { _, q in sendPrefill(q) }
        .onAppear { sendPrefill(app.askPrefill) }
    }

    private func scrollDown(_ proxy: ScrollViewProxy) {
        withAnimation(reduce ? nil : .easeOut(duration: 0.25)) { proxy.scrollTo("bottom") }
    }

    private func sendPrefill(_ q: String?) {
        guard let q, !app.offline else { return }
        app.askPrefill = nil
        Task { await vm.ask(q) }
    }

    // MARK: top

    private var topBar: some View {
        ZStack {
            Text("ask.eyebrow").font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 100).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                iconButton("clock.arrow.circlepath", "ask.history", id: "ask-history") { focused = false; showHistory = true }
                Spacer()
                if started { iconButton("square.and.pencil", "ask.new", id: "ask-new") { Haptic.selection(); vm.newConversation() } }
                iconButton("xmark", "common.close", id: "ask-close") { app.showAsk = false }
            }
        }
        .padding(.horizontal, KitLayout.gutter).frame(height: 56).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func iconButton(_ icon: String, _ label: LocalizedStringKey, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.ink)
                .frame(width: 36, height: 36).background(NirColor.surface, in: Circle()).overlay(Circle().strokeBorder(NirColor.rule, lineWidth: 1))
                .frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.kitPress).accessibilityLabel(Text(label)).accessibilityIdentifier(id)
    }

    // MARK: middle

    private var empty: some View {
        AskEmpty(name: firstName, offline: app.offline, state: vm.orb, context: context) { q in Task { await vm.ask(q) } } voice: { Task { await vm.enterVoiceMode() } }
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(Array(vm.turns.enumerated()), id: \.element.id) { i, t in
                VStack(alignment: .leading, spacing: 24) {
                    if i == 0 || !Calendar.current.isDate(t.createdAt, inSameDayAs: vm.turns[i - 1].createdAt) { AskDayHeader(date: t.createdAt) }
                    AskTurnView(turn: t, live: i == vm.turns.count - 1, orb: vm.orb, vm: vm, offline: app.offline,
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
            if vm.recording { AskVoicePill(vm: vm).transition(.move(edge: .bottom).combined(with: .opacity)) }
            if app.offline && started { Notice("ask.offline.body", severity: .info) }
            AskComposer(vm: vm, text: $text, offline: app.offline, focus: $focused, typing: {}, send: send, voiceMode: { Task { await vm.enterVoiceMode() } })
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

/// The assistant as its own full screen. The emergency screen still covers it when a question is an emergency.
struct AskScreen: View {
    @Environment(AppState.self) private var app
    var body: some View {
        @Bindable var app = app
        AskView()
            .fullScreenCover(item: $app.emergency) { info in EmergencyView(info: info) }
    }
}
