import SwiftUI
import AVFoundation
import Speech

struct AskCite: Identifiable { let id: String; let sourceType: String; let text: String }
struct AskSentence: Identifiable { let id = UUID(); let text: String; let cites: [String] }

struct AskTurn: Identifiable {
    enum Outcome { case streaming, answer, refusal, emergency, error }
    let id = UUID()
    var question: String
    var viaVoice = false
    var sentences: [AskSentence] = []
    var cites: [String: AskCite] = [:]
    var outcome: Outcome = .streaming
    var message: String?
    var trimmed = false
    var disclaimer: String?
    var audio: Data?
}

/// On device speech recognition, used only when the server's speech service is unavailable.
enum AppleSpeech {
    static func transcribe(_ wav: Data) async -> String? {
        let status = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard status == .authorized, let rec = SFSpeechRecognizer(locale: Locale(identifier: L.code == "en" ? "en-IN" : L.code)), rec.isAvailable else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ask-\(UUID().uuidString).wav")
        try? wav.write(to: url); defer { try? FileManager.default.removeItem(at: url) }
        let req = SFSpeechURLRecognitionRequest(url: url)
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        return await withCheckedContinuation { c in
            var done = false
            rec.recognitionTask(with: req) { r, e in
                guard !done else { return }
                if let r, r.isFinal { done = true; c.resume(returning: r.bestTranscription.formattedString) }
                else if e != nil { done = true; c.resume(returning: nil) }
            }
        }
    }
}

@Observable @MainActor
final class AskVM: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    var turns: [AskTurn] = []
    var mascot: NirmayaState = .idle
    var recording = false
    var busy = false
    var level: Double = 0
    var speaking = false
    private let recorder = VoiceRecorder()
    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var meterTimer: Timer?
    private var onEmergency: ((String) -> Void)?

    override init() { super.init(); synth.delegate = self }

    func bind(emergency: @escaping (String) -> Void) { onEmergency = emergency }

    // MARK: text, streamed from /api/patients/me/ask

    func ask(_ q: String, voice: Bool = false) async {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2, !busy else { return }
        busy = true; mascot = .thinking
        defer { busy = false }
        turns.append(AskTurn(question: text, viaVoice: voice))
        let i = turns.count - 1
        do {
            for try await ev in await APIClient.shared.stream("/api/patients/me/ask", body: ["question": text, "language": "auto"]) {
                apply(ev, to: i)
            }
            if turns[i].outcome == .streaming { turns[i].outcome = turns[i].sentences.isEmpty ? .error : .answer }
        } catch {
            turns[i].outcome = .error
            turns[i].message = (error as? APIError).map { L.error($0.code, fallback: $0.message.isEmpty ? L.t("error.generic") : $0.message) } ?? error.localizedDescription
        }
        settle(turns[i])
    }

    private func apply(_ ev: SSEEvent, to i: Int) {
        guard let obj = (try? JSONSerialization.jsonObject(with: ev.data)) as? [String: Any] else { return }
        switch ev.name {
        case "sentence":
            if let t = obj["text"] as? String {
                turns[i].sentences.append(AskSentence(text: t, cites: (obj["cites"] as? [Any])?.map { "\($0)" } ?? []))
                if mascot != .speaking { mascot = .thinking }
            }
        case "citations":
            for (k, v) in (obj["items"] as? [String: Any]) ?? [:] {
                if let d = v as? [String: Any] { turns[i].cites[k] = AskCite(id: k, sourceType: d["source_type"] as? String ?? "", text: d["text"] as? String ?? "") }
            }
        case "done": turns[i].outcome = .answer; turns[i].trimmed = obj["trimmed"] as? Bool ?? false; turns[i].disclaimer = obj["disclaimer"] as? String
        case "refusal": turns[i].outcome = .refusal; turns[i].message = obj["message"] as? String; turns[i].disclaimer = obj["disclaimer"] as? String
        case "emergency": turns[i].outcome = .emergency; turns[i].message = obj["message"] as? String
        case "error": turns[i].outcome = .error; turns[i].message = (obj["code"] as? String).map { L.error($0, fallback: obj["message"] as? String ?? "") } ?? obj["message"] as? String
        default: break
        }
    }

    private func settle(_ t: AskTurn) {
        switch t.outcome {
        case .emergency: mascot = .concerned; Haptic.warning(); onEmergency?(t.question)
        case .error: mascot = .error
        case .refusal: mascot = .idle
        default: mascot = .idle; Haptic.success()
        }
    }

    // MARK: voice: hold to talk, release to send, drag away to cancel. Nothing listens until the person touches the button.

    func startRecording() async {
        guard !recording, !busy else { return }
        guard await VoiceRecorder.permission() else { turns.append(AskTurn(question: "", outcome: .error, message: L.t("voice.no_permission"))); mascot = .error; return }
        do { try recorder.start(); recording = true; mascot = .listening; startMeter(); Haptic.light() }
        catch { turns.append(AskTurn(question: "", outcome: .error, message: error.localizedDescription)); mascot = .error }
    }

    func finishRecording(cancel: Bool) async {
        guard recording else { return }
        let wav = recorder.stop(); recording = false; stopMeter()
        if cancel { mascot = .idle; Haptic.warning(); return }
        Haptic.selection()
        await sendVoice(wav)
    }

    func sendVoice(_ wav: Data) async {
        busy = true; mascot = .thinking
        turns.append(AskTurn(question: L.t("voice.heard_placeholder"), viaVoice: true))
        let i = turns.count - 1
        do {
            let r: VoiceResult = try await APIClient.shared.multipart("/api/voice/turn", fields: ["language": "auto"], file: ("audio", "q.wav", "audio/wav", wav))
            turns[i].question = r.transcript
            fill(&turns[i], from: r.answer)
            busy = false
            if let b64 = r.audioWavBase64, let d = Data(base64Encoded: b64) { turns[i].audio = d; play(d) } else { settle(turns[i]) }
            if turns[i].outcome == .emergency { settle(turns[i]) }
        } catch let e as APIError where e.code == "STT_UNAVAILABLE" || e.code == "NETWORK_ERROR" {
            turns.removeLast(); busy = false
            if e.code == "STT_UNAVAILABLE", let text = await AppleSpeech.transcribe(wav), !text.isEmpty { await ask(text, voice: true) }
            else { turns.append(AskTurn(question: "", outcome: .error, message: e.errorDescription)); mascot = .error }
        } catch {
            turns[i].outcome = .error; turns[i].message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            busy = false; mascot = .error
        }
        busy = false
    }

    private func fill(_ t: inout AskTurn, from a: AskResult) {
        switch a.outcome {
        case "emergency": t.outcome = .emergency; t.message = a.message
        case "refusal": t.outcome = .refusal; t.message = a.message
        case "error": t.outcome = .error; t.message = a.message
        default:
            t.outcome = .answer
            t.sentences = a.sentences.map { AskSentence(text: $0.text, cites: $0.cites) }
            t.cites = a.citations.mapValues { AskCite(id: $0.sourceId, sourceType: $0.sourceType, text: $0.text) }
            t.trimmed = a.trimmed ?? false; t.disclaimer = a.disclaimer
        }
    }

    // MARK: speech out. Server audio when a voice turn returned it, otherwise the phone's own voice.

    func listen(_ t: AskTurn) {
        if speaking { stopSpeaking(); return }
        if let a = t.audio { play(a); return }
        let u = AVSpeechUtterance(string: t.sentences.map(\.text).joined(separator: " "))
        u.voice = AVSpeechSynthesisVoice(language: L.code == "en" ? "en-IN" : L.code)
        speaking = true; mascot = .speaking
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        synth.speak(u)
    }

    private func play(_ d: Data) {
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(data: d); player?.delegate = self; player?.isMeteringEnabled = true
        guard player?.play() == true else { mascot = .idle; return }
        speaking = true; mascot = .speaking; startMeter()
    }

    func stopSpeaking() { player?.stop(); synth.stopSpeaking(at: .immediate); speaking = false; stopMeter(); mascot = .idle }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in self.speaking = false; self.stopMeter(); self.mascot = .idle } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.speaking = false; self.mascot = .idle } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.speaking = false; self.mascot = .idle } }

    private func startMeter() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.recording { self.level = self.recorder.level }
                else if let p = self.player, p.isPlaying { p.updateMeters(); self.level = min(1, max(0, Double((p.averagePower(forChannel: 0) + 45) / 45))) }
            }
        }
    }
    private func stopMeter() { meterTimer?.invalidate(); meterTimer = nil; level = 0 }
}

struct AskView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var dts
    @State private var vm = AskVM()
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var pressStart: Date?
    @State private var toggled = false
    @State private var micDown = false
    @State private var sourceOpen: AskCite?

    private var started: Bool { !vm.turns.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.l) {
                        if vm.recording { listening }
                        else if !started { idle }
                        else { conversation }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, Space.margin).padding(.top, Space.m).padding(.bottom, Space.l)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.turns.last?.sentences.count) { _, _ in withAnimation { proxy.scrollTo("bottom") } }
                .onChange(of: vm.turns.count) { _, _ in withAnimation { proxy.scrollTo("bottom") } }
            }
            composer
        }
        .background(Color.paper.ignoresSafeArea())
        .navigationBarHidden(true)
        .sheet(item: $sourceOpen) { c in
            SheetScaffold(title: "source.title") {
                Chip(text: Text(verbatim: c.sourceType.replacingOccurrences(of: "_", with: " ")), icon: "doc.text", fg: .accentText)
                Text(verbatim: c.text).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                StateChip(.confirmed, "source.from_record")
            }.presentationDetents([.medium])
        }
        .task {
            vm.bind { q in app.raiseEmergency(q, selfHarm: false) }
            #if DEBUG
            if Launch.has("-listening") { vm.recording = true; vm.mascot = .listening; vm.level = 0.55 }
            if let q = Launch.value("-ask") { await vm.ask(q) }
            if let p = Launch.value("-autovoice") { await vm.sendVoice(VoiceRecorder.fakeSpeech(p)) }
            #endif
        }
        .onChange(of: app.askPrefill) { _, q in sendPrefill(q) }
        .onAppear { sendPrefill(app.askPrefill) }
    }

    private func sendPrefill(_ q: String?) {
        guard let q, !app.offline else { return }
        app.askPrefill = nil
        Task { await vm.ask(q) }
    }

    // MARK: idle

    private var idle: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text("ask.eyebrow").font(.eyebrow).textCase(.uppercase).tracking(0.6).foregroundStyle(Color.muted)
            VStack(spacing: Space.m) {
                ZStack { Circle().fill(Color.neem50).frame(width: 200, height: 200); NirmayaView(state: app.offline ? .sleeping : vm.mascot, size: 170) }
                Text(app.offline ? "ask.offline.title" : "ask.how_help").font(.display(32, relativeTo: .largeTitle)).foregroundStyle(Color.ink).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(app.offline ? "ask.offline.body" : "ask.sub").font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity)
            if !app.offline {
                SectionLabel("ask.try")
                VStack(spacing: Space.s) {
                    prompt("clock", "ask.prompt.dose")
                    prompt("testtube.2", "ask.prompt.hba1c")
                    prompt("stethoscope", "ask.prompt.visit")
                }
                Text("ask.safety_line").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
        }
    }

    private func prompt(_ icon: String, _ key: String) -> some View {
        Button { Task { await vm.ask(L.t(key)) } } label: {
            HStack(spacing: Space.m) {
                Image(systemName: icon).foregroundStyle(Color.accentText).frame(width: 28)
                Text(LocalizedStringKey(key)).font(.bodyUI).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.l).frame(minHeight: Space.rowMin)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card)).overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.line))
        }.buttonStyle(.plain)
    }

    // MARK: listening

    private var listening: some View {
        VStack(spacing: Space.l) {
            Text("ask.eyebrow").font(.eyebrow).textCase(.uppercase).tracking(0.6).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading)
            ZStack { Circle().fill(Color.neem50).frame(width: 200, height: 200); NirmayaView(state: .listening, size: 170, level: vm.level) }
            HStack(spacing: 5) {
                ForEach(0..<9, id: \.self) { i in
                    let base = [0.35, 0.5, 0.7, 0.9, 1, 0.9, 0.7, 0.5, 0.35][i]
                    Capsule().fill(Color.accent).frame(width: 6, height: reduce ? 26 : max(8, 44 * base * (0.25 + vm.level)))
                }
            }.frame(height: 48).accessibilityHidden(true)
            Chip(text: Text("ask.auto_language"), icon: "globe", fg: .muted)
            Card {
                Text("ask.listening").font(.rowTitle).foregroundStyle(Color.ink)
                Text("ask.release_to_send").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted)
            }
        }
    }

    // MARK: conversation

    private var conversation: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            ForEach(vm.turns) { t in
                VStack(alignment: .leading, spacing: Space.m) {
                    if !t.question.isEmpty {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(verbatim: t.question).font(.bodyUI).foregroundStyle(Color.ink).padding(Space.m)
                                .background(Color.neem50, in: RoundedRectangle(cornerRadius: Radius.card))
                            if t.viaVoice { StateChip(.draft, "ask.transcript_draft") }
                        }.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    answer(t, isLast: t.id == vm.turns.last?.id)
                }
            }
        }
    }

    @ViewBuilder private func answer(_ t: AskTurn, isLast: Bool) -> some View {
        let avatar: NirmayaState = isLast ? (t.outcome == .streaming ? .thinking : vm.mascot) : (t.outcome == .error ? .error : .idle)
        HStack(alignment: .top, spacing: Space.s) {
            NirmayaView(state: t.outcome == .refusal ? .idle : avatar, size: 52, level: isLast ? vm.level : 0)
            Group {
                switch t.outcome {
                case .streaming where t.sentences.isEmpty:
                    Card { HStack { ProgressView(); Text("ask.thinking").font(.bodyUI).foregroundStyle(Color.muted) } }
                case .refusal: refusal(t)
                case .emergency: Card(fill: .stopBg, stroke: .stop) { SeverityChip(severity: .stop); Text(verbatim: t.message ?? L.t("emergency.title")).font(.bodyUI).foregroundStyle(Color.ink) }.accessibilityIdentifier("emergency")
                case .error: Card { Chip(text: Text("ask.error.chip"), icon: "exclamationmark.triangle.fill", fg: .check, bg: .checkBg); Text(verbatim: t.message ?? L.t("error.generic")).font(.bodyUI).foregroundStyle(Color.ink) }
                default: answerCard(t)
                }
            }
        }
    }

    private func answerCard(_ t: AskTurn) -> some View {
        let order = orderedCites(t)
        return Card {
            if t.outcome == .answer { StateChip(.confirmed, "ask.cited_chip") } else { StateChip(.draft) }
            ForEach(t.sentences) { s in
                (Text(verbatim: s.text) + Text(verbatim: " " + s.cites.compactMap { order.firstIndex(of: $0).map { "[\($0 + 1)]" } }.joined()).font(.data(13, .medium, relativeTo: .footnote)).foregroundColor(Color.accentText))
                    .font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
            }
            if t.outcome == .answer {
                Button { vm.listen(t) } label: { Label(vm.speaking ? "ask.stop_listening" : "ask.listen", systemImage: vm.speaking ? "stop.fill" : "speaker.wave.2") }.buttonStyle(.quiet)
                if !order.isEmpty {
                    Text("assistant.sources").font(.sectionTitle).foregroundStyle(Color.muted)
                    ForEach(Array(order.enumerated()), id: \.offset) { i, id in
                        if let c = t.cites[id] { SourceChip(text: c.text, number: i + 1) { sourceOpen = c } }
                    }
                }
                if t.trimmed { Text("assistant.trimmed").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.check) }
                Text(verbatim: t.disclaimer ?? L.t("ask.not_advice")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
            }
        }.accessibilityIdentifier("answer")
    }

    private func refusal(_ t: AskTurn) -> some View {
        Card {
            StateChip(.unknown, "ask.no_source")
            Text("ask.refusal.title").font(.rowTitle).foregroundStyle(Color.ink)
            if let m = t.message { Text(verbatim: m).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true) }
            Text("ask.refusal.nodoubt").font(.bodyUI).foregroundStyle(Color.muted)
            Text("ask.try_instead").font(.sectionTitle).foregroundStyle(Color.muted)
            Label("ask.try.rephrase", systemImage: "arrow.triangle.2.circlepath").font(.bodyUI).foregroundStyle(Color.ink)
            Label("ask.try.call", systemImage: "phone").font(.bodyUI).foregroundStyle(Color.ink)
            Label("ask.try.add_doc", systemImage: "doc.badge.plus").font(.bodyUI).foregroundStyle(Color.ink)
        }.accessibilityIdentifier("refusal")
    }

    private func orderedCites(_ t: AskTurn) -> [String] {
        var seen: [String] = []
        for s in t.sentences { for c in s.cites where !seen.contains(c) { seen.append(c) } }
        return seen
    }

    // MARK: composer, always visible

    private var composer: some View {
        VStack(spacing: 0) {
            Divider().overlay(Color.line)
            HStack(spacing: Space.s) {
                TextField("", text: $text, prompt: Text("assistant.placeholder"), axis: .vertical).lineLimit(1...3)
                    .font(.bodyUI).focused($focused).submitLabel(.send).onSubmit { send() }
                    .padding(.horizontal, Space.m).frame(minHeight: Space.rowMin)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.input)).overlay(RoundedRectangle(cornerRadius: Radius.input).strokeBorder(Color.line))
                    .accessibilityLabel(Text("assistant.placeholder")).accessibilityIdentifier("ask-field").disabled(app.offline)
                Button(action: send) {
                    Image(systemName: "paperplane").font(.system(size: 20)).foregroundStyle(Color.accentText).frame(width: 56, height: 56)
                        .overlay(Circle().strokeBorder(Color.accentText, lineWidth: 1.5))
                }.disabled(vm.busy || app.offline || text.trimmingCharacters(in: .whitespaces).count < 2).opacity(text.trimmingCharacters(in: .whitespaces).count < 2 ? 0.5 : 1)
                    .accessibilityLabel(Text("assistant.send")).accessibilityIdentifier("send-question")
                mic
            }
            .padding(.horizontal, Space.margin).padding(.top, Space.s).padding(.bottom, 26)
        }.background(Color.paper)
    }

    /// Hold to talk, release to send, drag away to cancel. A short tap toggles listening for people who cannot hold.
    private var mic: some View {
        ZStack {
            if vm.recording && !reduce { Circle().fill(Color.accent.opacity(0.18)).frame(width: 72, height: 72).scaleEffect(1 + vm.level * 0.3) }
            Circle().fill(app.offline ? Color.unknown : Color.accent).frame(width: 56, height: 56)
            Image(systemName: vm.recording ? "waveform" : "mic.fill").font(.system(size: 22)).foregroundStyle(Color.onAccent)
        }
        .frame(width: 60, height: 60).contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard !app.offline else { return }
                if pressStart == nil {
                    pressStart = Date(); micDown = true
                    if vm.recording && toggled { return }
                    Task { await vm.startRecording() }
                }
            }
            .onEnded { v in
                guard !app.offline else { pressStart = nil; return }
                let held = Date().timeIntervalSince(pressStart ?? Date()); pressStart = nil; micDown = false
                let away = hypot(v.translation.width, v.translation.height) > 90
                if vm.recording && toggled { toggled = false; Task { await vm.finishRecording(cancel: away) }; return }
                if held < 0.3 && !away { toggled = true; return }   // tap: keep listening until the next tap
                Task { await vm.finishRecording(cancel: away) }
            })
        .accessibilityLabel(Text(vm.recording ? "voice.stop" : "voice.hold"))
        .accessibilityHint(Text("voice.hint"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { Task { if vm.recording { await vm.finishRecording(cancel: false) } else { await vm.startRecording() } } }
        .accessibilityIdentifier("mic")
    }

    private func send() {
        let q = text; text = ""; focused = false
        Task { await vm.ask(q) }
    }
}
