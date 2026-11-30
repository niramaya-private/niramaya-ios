import SwiftUI

/// Ask Nirmaya. The default is the full screen mascot (`AskAgentView`): it listens, thinks, speaks and reacts.
/// The conversation (`AskChatView`) is one tap away as a sheet, for anyone who wants to read it.
struct AskView: View {
    @Environment(AppState.self) private var app
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State var vm = AskVM()
    @State private var context = AskContext()
    @State var showChat = false
    @State var debugSheet: String?

    /// Where the cited item lives: Medicines for a medicine or dose, Today for an appointment, Records for everything else.
    static func tab(for sourceType: String) -> Int? {
        let t = sourceType.lowercased()
        if t.contains("medic") || t.contains("dose") { return 1 }
        if t.contains("appoint") { return 0 }
        if t.contains("lab") || t.contains("visit") || t.contains("doc") || t.contains("care") || t.contains("rx") || t.contains("prescription") || t.contains("record") { return 2 }
        return nil
    }

    var body: some View {
        AskAgentView(vm: vm, context: context, openChat: openChat, covered: showChat)
            .sheet(isPresented: $showChat) {
                AskChatView(vm: vm, context: context, close: { showChat = false }, voice: talkFromChat, debugSheet: debugSheet)
                    .presentationDetents([.large]).presentationDragIndicator(.visible)
            }
            .task {
                vm.reduceMotion = reduce
                AskHistory.shared.load(for: session.user?.id)
                vm.bind { q in app.raiseEmergency(q, selfHarm: false) }
                await context.load()
                #if DEBUG
                await debugLaunch()
                #endif
            }
            .onChange(of: app.askPrefill) { _, q in sendPrefill(q) }
            .onAppear { sendPrefill(app.askPrefill) }
            .onDisappear { if vm.voiceMode { vm.exitVoiceMode() }; vm.stopSpeaking() }
    }

    /// Reading the conversation means no microphone: the hands free loop stops first.
    private func openChat() {
        if vm.voiceMode { vm.exitVoiceMode() }
        showChat = true
    }

    private func talkFromChat() {
        showChat = false
        Task { try? await Task.sleep(for: .milliseconds(450)); await vm.enterVoiceMode() }
    }

    private func sendPrefill(_ q: String?) {
        guard let q, !app.offline else { return }
        app.askPrefill = nil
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
