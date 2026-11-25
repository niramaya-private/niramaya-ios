import SwiftUI
import AVFoundation

struct ChatTurn: Identifiable {
    let id = UUID()
    let question: String
    var result: AskResult?
    var error: String?
    var spoke = false
}

@Observable @MainActor
final class AssistantVM {
    var turns: [ChatTurn] = []
    var busy = false
    var recording = false
    private let recorder = VoiceRecorder()
    private var player: AVAudioPlayer?

    func ask(_ q: String) async {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2, !busy else { return }
        busy = true; defer { busy = false }
        turns.append(ChatTurn(question: text))
        let i = turns.count - 1
        do {
            turns[i].result = try await APIClient.shared.post("/api/patients/me/ask/sync", ["question": text, "language": "auto"])
        } catch { turns[i].error = error.localizedDescription }
    }

    func toggleMic() async {
        if recording {
            let wav = recorder.stop(); recording = false
            await sendVoice(wav)
        } else {
            guard await VoiceRecorder.permission() else { turns.append(ChatTurn(question: "", error: L.t("voice.no_permission"))); return }
            do { try recorder.start(); recording = true } catch { turns.append(ChatTurn(question: "", error: error.localizedDescription)) }
        }
    }

    func sendVoice(_ wav: Data) async {
        busy = true; defer { busy = false }
        turns.append(ChatTurn(question: L.t("voice.listening")))
        let i = turns.count - 1
        do {
            let r: VoiceResult = try await APIClient.shared.multipart("/api/voice/turn", fields: ["language": "auto"], file: ("audio", "q.wav", "audio/wav", wav))
            turns[i] = ChatTurn(question: r.transcript, result: r.answer)
            if let b64 = r.audioWavBase64, let d = Data(base64Encoded: b64) { player = try? AVAudioPlayer(data: d); player?.play() }
        } catch { turns[i].error = error.localizedDescription }
    }
}

struct AssistantView: View {
    @State private var vm = AssistantVM()
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        Card { Text("assistant.help").font(.subheadline).foregroundStyle(Color.muted) }
                        ForEach(vm.turns) { t in TurnView(turn: t).id(t.id) }
                    }.padding(16)
                }
                .onChange(of: vm.turns.count) { _, _ in if let last = vm.turns.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } } }
            }
            HStack(spacing: 8) {
                TextField("assistant.placeholder", text: $text, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder).focused($focused).accessibilityIdentifier("ask-field")
                    .submitLabel(.send).onSubmit { send() }
                Button { Task { await vm.toggleMic() } } label: { Image(systemName: vm.recording ? "stop.circle.fill" : "mic.circle.fill").font(.system(size: 34)).foregroundStyle(vm.recording ? Color.danger : Color.neem) }
                    .accessibilityLabel(L.t(vm.recording ? "voice.stop" : "voice.start")).accessibilityIdentifier("mic")
                Button(action: send) { Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)) }.disabled(vm.busy || text.trimmingCharacters(in: .whitespaces).count < 2)
                    .accessibilityLabel(L.t("assistant.send")).accessibilityIdentifier("send-question")
            }.padding(12).background(.bar)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("tab.assistant")
        .task {
            #if DEBUG
            if let q = Launch.value("-ask") { await vm.ask(q) }
            if let p = Launch.value("-autovoice") { await vm.sendVoice(VoiceRecorder.fakeSpeech(p)) }
            #endif
        }
        #if DEBUG
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("voice test") { Task { await vm.sendVoice(VoiceRecorder.fakeSpeech(Launch.value("-voice") ?? "What medicines am I taking?")) } }.font(.caption).accessibilityIdentifier("voice-test") } }
        #endif
    }

    private func send() { let q = text; text = ""; Task { await vm.ask(q) } }
}

struct TurnView: View {
    let turn: ChatTurn
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !turn.question.isEmpty {
                Text(turn.question).padding(10).background(Color.neem.opacity(0.14), in: RoundedRectangle(cornerRadius: 12)).frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let e = turn.error { ErrorBanner(message: e) }
            if let r = turn.result { AnswerView(result: r) }
        }
    }
}

struct AnswerView: View {
    let result: AskResult
    var body: some View {
        switch result.outcome {
        case "emergency":
            VStack(alignment: .leading, spacing: 6) {
                Label("assistant.emergency", systemImage: "exclamationmark.octagon.fill").font(.headline)
                Text(result.message ?? "")
            }.padding(14).foregroundStyle(Color.danger).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.dangerBg, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.danger, lineWidth: 2))
                .accessibilityIdentifier("emergency")
        case "refusal":
            Card { Label("assistant.no_answer", systemImage: "hand.raised").font(.headline); Text(result.message ?? "") }.accessibilityIdentifier("refusal")
        case "error":
            ErrorBanner(message: result.message ?? L.t("error.generic"))
        default:
            let order = orderedCites()
            Card {
                ForEach(result.sentences) { s in
                    (Text(s.text) + Text(" " + s.cites.compactMap { order.firstIndex(of: $0).map { "[\($0 + 1)]" } }.joined()).font(.caption).foregroundColor(Color.neemDark).baselineOffset(4))
                }
                Divider()
                Text("assistant.sources").font(.caption.bold()).foregroundStyle(Color.muted)
                ForEach(Array(order.enumerated()), id: \.offset) { i, id in
                    if let c = result.citations[id] { Text("\(i + 1). \(c.text)").font(.caption).foregroundStyle(Color.muted) }
                }
                if result.trimmed == true { Text("assistant.trimmed").font(.caption).foregroundStyle(Color.draft) }
                if let d = result.disclaimer { Text(d).font(.caption2).foregroundStyle(Color.muted) }
            }.accessibilityIdentifier("answer")
        }
    }

    private func orderedCites() -> [String] {
        var seen: [String] = []
        for s in result.sentences { for c in s.cites where !seen.contains(c) { seen.append(c) } }
        return seen
    }
}
