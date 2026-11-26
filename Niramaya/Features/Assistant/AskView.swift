import SwiftUI
import AVFoundation
import Speech

struct AskCite: Identifiable { let id: String; let sourceType: String; let text: String }
struct AskSentence: Identifiable { let id = UUID(); let text: String; let cites: [String] }

/// One thing the assistant did on the way to the answer (the API names them: plan, index, retrieve, verify, answer, gate).
struct AskStep: Identifiable { let id: String; var done = false }

struct AskTurn: Identifiable {
    enum Outcome { case streaming, answer, smalltalk, refusal, emergency, error }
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
    var steps: [AskStep] = []
    var code: String?
    /// An honest note under the answer, for example when reading aloud is not possible.
    var notice: String?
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
    var orb: OrbState = .idle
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
        busy = true; orb = .thinking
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
        finishSteps(i)
        settle(turns[i])
    }

    private func apply(_ ev: SSEEvent, to i: Int) {
        guard let obj = (try? JSONSerialization.jsonObject(with: ev.data)) as? [String: Any] else { return }
        switch ev.name {
        case "step":
            if let n = obj["name"] as? String, !turns[i].steps.contains(where: { $0.id == n }) {
                for k in turns[i].steps.indices { turns[i].steps[k].done = true }
                turns[i].steps.append(AskStep(id: n))
            }
        case "sentence":
            if let t = obj["text"] as? String {
                turns[i].sentences.append(AskSentence(text: t, cites: (obj["cites"] as? [Any])?.map { "\($0)" } ?? []))
                if orb != .speaking { orb = .thinking }
            }
        case "citations":
            for (k, v) in (obj["items"] as? [String: Any]) ?? [:] {
                if let d = v as? [String: Any] { turns[i].cites[k] = AskCite(id: k, sourceType: d["source_type"] as? String ?? "", text: d["text"] as? String ?? "") }
            }
        case "done": turns[i].outcome = .answer; turns[i].trimmed = obj["trimmed"] as? Bool ?? false; turns[i].disclaimer = obj["disclaimer"] as? String
        case "smalltalk": turns[i].outcome = .smalltalk; turns[i].message = obj["message"] as? String; finishSteps(i)
        case "refusal": turns[i].outcome = .refusal; turns[i].code = obj["code"] as? String; turns[i].message = obj["message"] as? String; turns[i].disclaimer = obj["disclaimer"] as? String
        case "emergency": turns[i].outcome = .emergency; turns[i].message = obj["message"] as? String
        case "error": turns[i].outcome = .error; turns[i].message = (obj["code"] as? String).map { L.error($0, fallback: obj["message"] as? String ?? "") } ?? obj["message"] as? String
        default: break
        }
    }

    private func finishSteps(_ i: Int) { for k in turns[i].steps.indices { turns[i].steps[k].done = true } }

    private func settle(_ t: AskTurn) {
        switch t.outcome {
        case .emergency: orb = .idle; Haptic.warning(); onEmergency?(t.question)
        case .error: orb = .error
        case .refusal: orb = .idle
        default: orb = .idle; Haptic.success()
        }
    }

    // MARK: voice: hold to talk, release to send, drag away to cancel. Nothing listens until the person touches the button.

    func startRecording() async {
        guard !recording, !busy else { return }
        guard await VoiceRecorder.permission() else { turns.append(AskTurn(question: "", outcome: .error, message: L.t("voice.no_permission"))); orb = .error; return }
        do { try recorder.start(); recording = true; orb = .listening; startMeter(); Haptic.light() }
        catch { turns.append(AskTurn(question: "", outcome: .error, message: error.localizedDescription)); orb = .error }
    }

    func finishRecording(cancel: Bool) async {
        guard recording else { return }
        let wav = recorder.stop(); recording = false; stopMeter()
        if cancel { orb = .idle; Haptic.warning(); return }
        Haptic.selection()
        await sendVoice(wav)
    }

    func sendVoice(_ wav: Data) async {
        busy = true; orb = .thinking
        turns.append(AskTurn(question: L.t("voice.heard_placeholder"), viaVoice: true))
        let i = turns.count - 1
        do {
            let r: VoiceResult = try await APIClient.shared.multipart("/api/voice/turn", fields: ["language": "auto"], file: ("audio", "q.wav", "audio/wav", wav))
            turns[i].question = r.transcript
            fill(&turns[i], from: r.answer)
            busy = false
            if let b64 = r.audioWavBase64, let d = Data(base64Encoded: b64) { turns[i].audio = d; play(d) }
            else { if r.audioError != nil { turns[i].notice = L.t("ask.listen.unavailable") }; settle(turns[i]) }
            finishSteps(i)
            if turns[i].outcome == .emergency { settle(turns[i]) }
        } catch let e as APIError where e.code == "STT_UNAVAILABLE" || e.code == "NETWORK_ERROR" {
            turns.removeLast(); busy = false
            if e.code == "STT_UNAVAILABLE", let text = await AppleSpeech.transcribe(wav), !text.isEmpty { await ask(text, voice: true) }
            else { turns.append(AskTurn(question: "", outcome: .error, message: e.errorDescription)); orb = .error }
        } catch {
            turns[i].outcome = .error; turns[i].message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            busy = false; orb = .error
        }
        busy = false
    }

    private func fill(_ t: inout AskTurn, from a: AskResult) {
        switch a.outcome {
        case "smalltalk": t.outcome = .smalltalk; t.message = a.message
        case "emergency": t.outcome = .emergency; t.message = a.message
        case "refusal": t.outcome = .refusal; t.message = a.message; t.code = a.code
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
        guard let i = turns.firstIndex(where: { $0.id == t.id }) else { return }
        let voice = AVSpeechSynthesisVoice(language: L.code == "en" ? "en-IN" : L.code)
        guard voice != nil else { turns[i].notice = L.t("ask.listen.unavailable"); Haptic.warning(); return }
        turns[i].notice = nil
        let u = AVSpeechUtterance(string: t.sentences.map(\.text).joined(separator: " "))
        u.voice = voice
        speaking = true; orb = .speaking
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        synth.speak(u)
    }

    private func play(_ d: Data) {
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(data: d); player?.delegate = self; player?.isMeteringEnabled = true
        guard player?.play() == true else { orb = .idle; return }
        speaking = true; orb = .speaking; startMeter()
    }

    func stopSpeaking() { player?.stop(); synth.stopSpeaking(at: .immediate); speaking = false; stopMeter(); orb = .idle }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in self.speaking = false; self.stopMeter(); self.orb = .idle } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.speaking = false; self.orb = .idle } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.speaking = false; self.orb = .idle } }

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
    @State private var vm = AskVM()
    @State private var engine = NirmayaMascotEngine()
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var pressStart: Date?
    @State private var toggled = false
    @State private var sourceOpen: AskCite?

    /// Where the cited item lives: Medicines for a medicine or dose, Today for an appointment, Records for everything else.
    static func tab(for sourceType: String) -> Int? {
        let t = sourceType.lowercased()
        if t.contains("medic") || t.contains("dose") { return 1 }
        if t.contains("appoint") { return 0 }
        if t.contains("lab") || t.contains("visit") || t.contains("doc") || t.contains("care") || t.contains("rx") || t.contains("prescription") || t.contains("record") { return 2 }
        return nil
    }

    private var started: Bool { !vm.turns.isEmpty }

    private var signal: OrbSignal {
        OrbSignal(
            state: app.offline ? .idle : vm.orb,
            userLevel: vm.recording ? vm.level : 0,
            agentLevel: vm.speaking ? vm.level : 0,
            isTyping: focused,
            needsYou: !app.flags.isEmpty
        )
    }

    private var statusKey: LocalizedStringKey {
        if app.offline { return "ask.offline.title" }
        if vm.recording { return "ask.listening" }
        if vm.busy { return "ask.thinking" }
        if vm.speaking { return "ask.speaking" }
        if !app.flags.isEmpty && !started { return "ask.needs_you" }
        return started ? "ask.status.ready" : "ask.how_help"
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                        mascotBlock
                        if !started && !vm.recording { idle } else if started { conversation }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, KitLayout.gutter).padding(.top, KitLayout.titleTop).padding(.bottom, 16)
                    .containerRelativeFrame(.horizontal)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.turns.last?.sentences.count) { _, _ in withAnimation { proxy.scrollTo("bottom") } }
                .onChange(of: vm.turns.count) { _, _ in withAnimation { proxy.scrollTo("bottom") } }
            }
            composer
        }
        .background(NirColor.background.ignoresSafeArea())
        .navigationTitle("tab.ask.a11y")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { app.showAsk = false } label: { Image(systemName: "xmark") }
                    .accessibilityLabel(Text("common.close")).accessibilityIdentifier("ask-close")
            }
        }
        .sheet(item: $sourceOpen) { c in
            NirSheet(title: "source.title") {
                TagChip(text: Text(verbatim: c.sourceType.replacingOccurrences(of: "_", with: " ")), icon: "doc.text")
                Text(verbatim: c.text).font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                StateChip(.confirmed, "source.from_record")
                if let tab = Self.tab(for: c.sourceType) {
                    Button { sourceOpen = nil; app.showAsk = false; app.tab = tab } label: { Label("source.open", systemImage: "arrow.right").frame(maxWidth: .infinity) }
                        .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("source-open")
                }
            }.presentationDetents([.medium])
        }
        .task {
            vm.bind { q in app.raiseEmergency(q, selfHarm: false) }
            #if DEBUG
            if Launch.has("-listening") { vm.recording = true; vm.orb = .listening; vm.level = 0.55 }
            if let q = Launch.value("-ask") { await vm.ask(q); if Launch.has("-opensource") { sourceOpen = vm.turns.last?.cites.values.first } }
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

    // MARK: mascot

    private var mascotBlock: some View {
        VStack(spacing: 6) {
            NirmayaMascotView(size: 176, engine: engine) { signal }
                .scaleEffect(started ? 0.56 : 1)
                .frame(width: 176, height: started ? 120 : 250)
                .frame(maxWidth: .infinity)
                .animation(.snappy(duration: 0.25), value: started)
                .accessibilityHidden(true)
            Text(statusKey)
                .font(started || vm.recording || vm.busy ? .ui(15, .uiMedium) : .display(30, relativeTo: .title))
                .tracking(started ? 0 : -30 * 0.035)
                .foregroundStyle(started || vm.recording || vm.busy ? NirColor.dim2 : NirColor.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            if !started && !vm.recording {
                Text(app.offline ? "ask.offline.body" : "ask.sub")
                    .font(.ui(15)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
            }
            if vm.recording {
                KitDataCaption(L.t("ask.release_to_send"))
                    .padding(.top, 4)
            }
        }
    }

    // MARK: idle

    @ViewBuilder private var idle: some View {
        if !app.offline {
            VStack(alignment: .leading, spacing: 10) {
                prompt("clock", "ask.prompt.dose")
                prompt("testtube.2", "ask.prompt.hba1c")
                prompt("stethoscope", "ask.prompt.visit")
            }
            .padding(.top, 10)
        }
    }

    private func prompt(_ icon: String, _ key: String) -> some View {
        Button { Task { await vm.ask(L.t(key)) } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.ink)
                    .frame(width: NirSpace.chip, height: NirSpace.chip).overlay(Circle().strokeBorder(NirColor.ink, lineWidth: 1))
                Text(LocalizedStringKey(key)).font(.ui(15, .uiMedium)).foregroundStyle(NirColor.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(minHeight: 56)
            .background(NirColor.surface, in: Capsule()).overlay(Capsule().strokeBorder(NirColor.rule, lineWidth: 1))
        }.buttonStyle(.kitPress)
    }

    // MARK: conversation

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(vm.turns) { t in
                VStack(alignment: .leading, spacing: 10) {
                    if !t.question.isEmpty {
                        VStack(alignment: .trailing, spacing: 6) {
                            Text(verbatim: t.question).font(.ui(15)).foregroundStyle(NirColor.ink).padding(.horizontal, 14).padding(.vertical, 10)
                                .background(NirColor.wash, in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20, style: .continuous))
                            if t.viaVoice { StateChip(.draft, "ask.transcript_draft") }
                        }.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    answer(t)
                }
            }
        }
    }

    @ViewBuilder private func answer(_ t: AskTurn) -> some View {
        switch t.outcome {
        case .streaming where t.sentences.isEmpty:
            StepsPanel(steps: t.steps)
        case .smalltalk:
            Text(verbatim: t.message ?? "").font(.ui(16)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4).accessibilityIdentifier("smalltalk")
        case .refusal: refusal(t)
        case .emergency:
            VStack(alignment: .leading, spacing: 10) {
                SeverityChip(severity: .stop)
                Text(verbatim: t.message ?? L.t("emergency.title")).font(.ui(15)).foregroundStyle(NirColor.ink)
            }
            .padding(KitLayout.panelPadding).frame(maxWidth: .infinity, alignment: .leading)
            .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.alert, lineWidth: 1.5))
            .accessibilityIdentifier("emergency")
        case .error:
            KitPanel {
                VStack(alignment: .leading, spacing: 10) {
                    SeverityChip(severity: .notChecked, text: "ask.error.chip")
                    Text(verbatim: t.message ?? L.t("error.generic")).font(.ui(15)).foregroundStyle(NirColor.ink)
                }
            }
        default: answerCard(t)
        }
    }

    private func answerCard(_ t: AskTurn) -> some View {
        let order = orderedCites(t)
        return KitPanel {
            VStack(alignment: .leading, spacing: 12) {
                StateChip(.draft, "ask.draft_chip")
                ForEach(t.sentences) { s in
                    Text("\(Text(verbatim: s.text))\(Text(verbatim: " " + s.cites.compactMap { order.firstIndex(of: $0).map { "[\($0 + 1)]" } }.joined()).font(.figure(13)).foregroundColor(NirColor.dim2))")
                        .font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                }
                if t.outcome == .answer {
                    Button { vm.listen(t) } label: { Label(vm.speaking ? "ask.stop_listening" : "ask.listen", systemImage: vm.speaking ? "stop.fill" : "speaker.wave.2") }.buttonStyle(.kitQuiet)
                    if !order.isEmpty {
                        KitHairline()
                        Text("assistant.sources").font(.ui(13, .uiMedium)).foregroundStyle(NirColor.dim2)
                        ForEach(Array(order.enumerated()), id: \.offset) { i, id in
                            if let c = t.cites[id] { SourceChip(text: c.text, number: i + 1) { sourceOpen = c } }
                        }
                    }
                    if t.trimmed { Text("assistant.trimmed").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                    if let n = t.notice { Notice(verbatim: n) }
                }
            }
        }.accessibilityIdentifier("answer")
    }

    private func refusal(_ t: AskTurn) -> some View {
        KitPanel {
            VStack(alignment: .leading, spacing: 10) {
                StateChip(.unknown, t.code == "ADVICE_NOT_ALLOWED" ? "ask.no_advice" : "ask.no_source")
                if let m = t.message { Text(verbatim: m).font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
                else { Text("ask.refusal.title").font(.ui(16, .uiStrong)).foregroundStyle(NirColor.ink) }
                if t.code != "ADVICE_NOT_ALLOWED" {
                    KitHairline()
                    Text("ask.try_instead").font(.ui(13, .uiMedium)).foregroundStyle(NirColor.dim2)
                    Label("ask.try.rephrase", systemImage: "arrow.triangle.2.circlepath").font(.ui(15)).foregroundStyle(NirColor.ink)
                    Label("ask.try.call", systemImage: "phone").font(.ui(15)).foregroundStyle(NirColor.ink)
                    Label("ask.try.add_doc", systemImage: "doc.badge.plus").font(.ui(15)).foregroundStyle(NirColor.ink)
                }
            }
        }.accessibilityIdentifier("refusal")
    }

    private func orderedCites(_ t: AskTurn) -> [String] {
        var seen: [String] = []
        for s in t.sentences { for c in s.cites where !seen.contains(c) { seen.append(c) } }
        return seen
    }

    // MARK: composer, always visible

    private var composer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField("", text: $text, prompt: Text("assistant.placeholder").foregroundStyle(NirColor.dim), axis: .vertical).lineLimit(1...3)
                    .font(.ui(16)).foregroundStyle(NirColor.ink).tint(NirColor.ink).focused($focused).submitLabel(.send).onSubmit { send() }
                    .onChange(of: text) { _, _ in engine.keystroke() }
                    .accessibilityLabel(Text("assistant.placeholder")).accessibilityIdentifier("ask-field").disabled(app.offline)
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).foregroundStyle(NirColor.background)
                        .frame(width: 32, height: 32).background(NirColor.ink, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(vm.busy || app.offline || text.trimmingCharacters(in: .whitespaces).count < 2)
                .opacity(text.trimmingCharacters(in: .whitespaces).count < 2 ? 0.35 : 1)
                .accessibilityLabel(Text("assistant.send")).accessibilityIdentifier("send-question")
            }
            .padding(.leading, 18).padding(.trailing, 8).frame(minHeight: 54)
            .background(NirColor.surface, in: Capsule()).overlay(Capsule().strokeBorder(focused ? NirColor.ink : NirColor.line, lineWidth: focused ? 2 : 1))
            mic
        }
        .padding(.horizontal, KitLayout.gutter).padding(.vertical, 10)
        .background(NirColor.background)
    }

    /// Hold to talk, release to send, drag away to cancel. A short tap toggles listening for people who cannot hold.
    /// Nothing listens until the person touches the button.
    private var mic: some View {
        ZStack {
            if vm.recording && !reduce { Circle().fill(NirColor.pink.opacity(0.5)).frame(width: 70, height: 70).scaleEffect(1 + vm.level * 0.3) }
            Circle().fill(app.offline ? NirColor.dim : (vm.recording ? NirColor.pink : NirColor.ink)).frame(width: 54, height: 54)
            Circle().strokeBorder(NirColor.ink, lineWidth: vm.recording ? 1.5 : 0).frame(width: 54, height: 54)
            Image(systemName: vm.recording ? "waveform" : "mic.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(vm.recording ? NirColor.onField : NirColor.background)
        }
        .frame(width: 60, height: 60).contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !app.offline else { return }
                if pressStart == nil {
                    pressStart = Date()
                    if vm.recording && toggled { return }
                    Task { await vm.startRecording() }
                }
            }
            .onEnded { v in
                guard !app.offline else { pressStart = nil; return }
                let held = Date().timeIntervalSince(pressStart ?? Date()); pressStart = nil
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
        engine.sent()
        Task { await vm.ask(q) }
    }
}


/// The assistant's steps, one row each: a spinner while it works on it, a check when it is done.
struct StepsPanel: View {
    let steps: [AskStep]

    var body: some View {
        KitPanel(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                if steps.isEmpty { row(AskStep(id: "plan")) }
                ForEach(steps) { row($0) }
            }
            .animation(.easeOut(duration: 0.2), value: steps.count)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("steps")
    }

    private func row(_ st: AskStep) -> some View {
        HStack(spacing: 12) {
            ZStack {
                if st.done {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.onField)
                        .frame(width: 22, height: 22).background(NirColor.mint, in: Circle())
                } else {
                    ProgressView().controlSize(.small).tint(NirColor.pine2).frame(width: 22, height: 22)
                }
            }
            Text(verbatim: L.t("ask.step." + st.id)).font(.ui(15, st.done ? .ui : .uiMedium, relativeTo: .body))
                .foregroundStyle(st.done ? NirColor.dim2 : NirColor.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// The assistant as its own full screen: a title and one Close button, nothing else in the bar.
struct AskScreen: View {
    @Environment(AppState.self) private var app
    var body: some View {
        @Bindable var app = app
        NavigationStack { AskView() }
            .fullScreenCover(item: $app.emergency) { info in EmergencyView(info: info) }
    }
}
