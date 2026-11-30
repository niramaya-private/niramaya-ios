import SwiftUI
import AVFoundation
import Speech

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

/// The answer language the person picked in the composer. "auto" lets the API read the language of the question.
enum AskLanguage {
    static let key = "askLanguage"
    static var options: [(code: String, name: String)] { [("auto", L.t("ask.auto_language"))] + Config.languages.map { ($0.code, $0.name) } }
    static func short(_ code: String) -> String { code == "auto" ? L.t("ask.lang.auto") : code.uppercased() }
}

/// "Read answers aloud", remembered on this phone. On until the person switches it off: the assistant is a voice first.
enum AskSettings {
    static let readAloudKey = "askReadAloud"
    static var readAloud: Bool { get { UserDefaults.standard.object(forKey: readAloudKey) as? Bool ?? true } set { UserDefaults.standard.set(newValue, forKey: readAloudKey) } }
}

/// What the app sends to POST /api/agent/run. The API decides everything else.
private struct RunBody: Encodable {
    struct Turn: Encodable { let role: String; let content: String }
    let message: String
    let language: String
    let voice: Bool
    let history: [Turn]
}

private struct Transcript: Decodable { let text: String; let language: String?; let simulated: Bool? }

@Observable @MainActor
final class AskVM: NSObject, AVSpeechSynthesizerDelegate {
    var turns: [AskTurn] = []
    var conversationId = UUID()
    var phase: AskPhase = .idle
    var recording = false
    var paused = false
    var busy = false
    var level: Double = 0
    /// The last 40 samples of the level, newest last, for the waveform.
    var bars: [Double] = Array(repeating: 0, count: 40)
    var recordSeconds = 0
    var speaking = false
    /// Which turn is being read aloud, and how far along it is (0...1).
    var speakingTurn: UUID?
    var speakProgress: Double = 0
    var voiceMode = false
    /// True while the phone's own voice (or a demo) is speaking: it has no level meter, so the mascot's mouth follows a synthetic envelope.
    var syntheticVoice = false
    var language: String = UserDefaults.standard.string(forKey: AskLanguage.key) ?? "auto" {
        didSet { UserDefaults.standard.set(language, forKey: AskLanguage.key) }
    }
    var readAloud: Bool = AskSettings.readAloud {
        didSet { AskSettings.readAloud = readAloud; if !readAloud, !voiceMode { stopSpeaking() } }
    }
    /// Shown under the composer while a recording is being turned into words.
    var transcribing = false

    private let recorder = VoiceRecorder()
    private let speaker = AskSpeaker()
    private let synth = AVSpeechSynthesizer()
    private var meterTimer: Timer?
    private var recordStart = Date()
    private var heardSpeech = false
    private var silentSince: Date?
    private var recent: [Double] = []
    /// The recorded welcome (Sarvam voice, Hindi) played once each time the Ask screen opens.
    var greeted = false
    private var greetPlayer: AVAudioPlayer?
    private var floorLevel = 0.06
    private var voicedTicks = 0
    private var lastVoice: Date?
    private var onEmergency: ((String) -> Void)?
    private var spokenLength = 1
    private var revealTask: Task<Void, Never>?
    var reduceMotion = false

    override init() { super.init(); synth.delegate = self }

    func bind(emergency: @escaping (String) -> Void) { onEmergency = emergency }

    // MARK: conversations

    func newConversation() {
        stopSpeaking(); revealTask?.cancel(); if recording { Task { await finishRecording(cancel: true) } }
        turns = []; conversationId = UUID(); phase = .idle
    }

    func open(_ c: AskConversation) {
        stopSpeaking(); revealTask?.cancel()
        turns = c.turns; conversationId = c.id; phase = .idle
    }

    private func save() {
        let done = turns.filter { $0.outcome != .streaming && !$0.question.isEmpty }
        AskHistory.shared.upsert(AskConversation(id: conversationId, turns: done))
    }

    /// The last few finished turns, sent with a new question so a short follow up ("and tomorrow?") makes sense. Plain words, no source numbers.
    private func history() -> [RunBody.Turn] {
        turns.filter { $0.outcome == .answer || $0.outcome == .smalltalk }.suffix(3).flatMap { [RunBody.Turn(role: "user", content: String($0.question.prefix(500))), RunBody.Turn(role: "assistant", content: String($0.plainText.prefix(900)))] }
    }

    // MARK: text, streamed from /api/agent/run

    /// `viaVoice` turns are read aloud. A typed question is read aloud only when the person switched that on.
    func ask(_ q: String, voice: Bool = false, language forced: String? = nil, existing: Int? = nil) async {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2, existing != nil || !busy else { return }
        busy = true; phase = .thinking; Haptic.light()
        defer { busy = false }
        let spoken = voice || readAloud || voiceMode
        let hist = history()
        let i: Int
        if let existing { i = existing } else { turns.append(AskTurn(question: text, viaVoice: voice)); i = turns.count - 1 }
        let t0 = Date()
        do {
            let body = RunBody(message: text, language: forced ?? language, voice: spoken, history: hist)
            for try await ev in await APIClient.shared.stream("/api/agent/run", body: body) { apply(ev, to: i) }
            if turns[i].outcome == .streaming { turns[i].outcome = turns[i].sentences.isEmpty ? .error : .answer }
        } catch {
            turns[i].outcome = .error
            turns[i].message = (error as? APIError).map { L.error($0.code, fallback: $0.message.isEmpty ? L.t("error.generic") : $0.message) } ?? error.localizedDescription
        }
        #if DEBUG
        if let tm = turns[i].timings { print("ASK timings", tm, "roundtrip_ms", Int(Date().timeIntervalSince(t0) * 1000)) }
        #endif
        finishSteps(i)
        settle(i, spoken: spoken, voice: voice || voiceMode)
        save()
    }

    /// Ask the same question again after an error.
    func retry(_ t: AskTurn) async {
        guard let i = turns.firstIndex(where: { $0.id == t.id }), !busy else { return }
        let q = t.question, v = t.viaVoice; turns.remove(at: i)
        await ask(q, voice: v)
    }

    private func apply(_ ev: SSEEvent, to i: Int) {
        guard let obj = (try? JSONSerialization.jsonObject(with: ev.data)) as? [String: Any] else { return }
        switch ev.name {
        case "step":
            guard let n = obj["name"] as? String else { return }
            let running = (obj["status"] as? String) == "running"
            if let k = turns[i].steps.firstIndex(where: { $0.id == n }) { if !running { turns[i].steps[k].done = true } }
            else { for k in turns[i].steps.indices { turns[i].steps[k].done = true }; turns[i].steps.append(AskStep(id: n, done: !running)) }
        case "answer":
            guard let a = try? JSON.decoder.decode(AskRunAnswer.self, from: ev.data) else { turns[i].outcome = .error; return }
            AskRun.fill(&turns[i], a)
            finishSteps(i)
            if turns[i].outcome == .answer { reveal(i) }
        case "error":
            turns[i].outcome = .error
            turns[i].message = (obj["code"] as? String).map { L.error($0, fallback: obj["message"] as? String ?? "") } ?? obj["message"] as? String
        default: break
        }
    }

    private func finishSteps(_ i: Int) { guard i < turns.count else { return }; for k in turns[i].steps.indices { turns[i].steps[k].done = true } }

    /// The words appear one after another, quickly (a long answer in about a second and a half). Reduce Motion shows it whole.
    private func reveal(_ i: Int) {
        revealTask?.cancel()
        guard !reduceMotion else { turns[i].revealed = nil; return }
        let id = turns[i].id, total = turns[i].wordCount
        guard total > 4 else { turns[i].revealed = nil; return }
        turns[i].revealed = 0
        let step = max(1, total / 45)
        revealTask = Task { @MainActor in
            var n = 0
            while n < total, !Task.isCancelled {
                n = min(total, n + step)
                if let k = turns.firstIndex(where: { $0.id == id }) { turns[k].revealed = n < total ? n : nil }
                try? await Task.sleep(for: .milliseconds(32))
            }
            if let k = turns.firstIndex(where: { $0.id == id }) { turns[k].revealed = nil }
        }
    }

    private func settle(_ i: Int, spoken: Bool, voice: Bool) {
        let t = turns[i]
        switch t.outcome {
        case .emergency: phase = .idle; Haptic.warning(); onEmergency?(t.question)
        case .error: phase = .error
        case .refusal: phase = .idle
        default: phase = .idle; Haptic.success()
        }
        guard spoken, t.outcome != .error else { return }
        Task { await speak(turnId: t.id, route: voice ? .voiceTurn : .readAloud) }
    }

    // MARK: voice. Hold to talk and let go, or tap to start and tick to send. Nothing listens until the person touches a button.

    func startRecording() async {
        guard !recording, !busy else { return }
        stopSpeaking()   // barge in: the mic always wins over the voice
        guard await VoiceRecorder.permission() else { turns.append(AskTurn(question: "", outcome: .error, message: L.t("voice.no_permission"))); phase = .error; voiceMode = false; return }
        do {
            try recorder.start()
            recording = true; paused = false; phase = .listening; recordStart = Date(); recordSeconds = 0
            heardSpeech = false; silentSince = nil; recent = []; floorLevel = 0.06; voicedTicks = 0; lastVoice = nil
            bars = Array(repeating: 0, count: bars.count)
            startMeter(); Haptic.light()
        } catch { turns.append(AskTurn(question: "", outcome: .error, message: error.localizedDescription)); phase = .error; voiceMode = false }
    }

    func togglePause() {
        guard recording else { return }
        paused.toggle(); recorder.paused = paused; Haptic.selection()
        phase = paused ? .idle : .listening
    }

    func finishRecording(cancel: Bool) async {
        guard recording else { return }
        let wav = recorder.stop(); recording = false; paused = false; stopMeter()
        if cancel { phase = .idle; Haptic.warning(); return }
        Haptic.selection()
        await sendVoice(wav)
    }

    /// Speech to text on the server (Sarvam, the language the person picked or detected), then the same run as a typed question.
    func sendVoice(_ wav: Data) async {
        busy = true; transcribing = true; phase = .thinking
        turns.append(AskTurn(question: L.t("voice.heard_placeholder"), viaVoice: true))
        let i = turns.count - 1
        let lang = language == "auto" ? "auto" : language
        var text = "", heard: String?
        do {
            let r: Transcript = try await APIClient.shared.rawUpload("/api/agent/transcribe?lang=\(lang)", body: wav, contentType: "audio/wav")
            text = r.text; heard = r.language
        } catch let e as APIError where e.code == "STT_UNAVAILABLE" || e.code == "NETWORK_ERROR" {
            if e.code == "STT_UNAVAILABLE", let t = await AppleSpeech.transcribe(wav), !t.isEmpty { text = t }
            else { fail(i, e.errorDescription) ; return }
        } catch let e as APIError where e.code == "NO_SPEECH" {
            fail(i, e.errorDescription); return
        } catch { fail(i, (error as? APIError)?.errorDescription ?? error.localizedDescription); return }
        transcribing = false
        turns[i].question = text
        busy = false
        await ask(text, voice: true, language: language == "auto" ? (heard ?? "auto") : language, existing: i)
        if voiceMode, turns.last?.outcome == .error { try? await Task.sleep(for: .seconds(2)); await resumeHandsFree() }
    }

    private func fail(_ i: Int, _ message: String?) {
        transcribing = false; busy = false; phase = .error
        turns[i].outcome = .error; turns[i].message = message; turns[i].question = ""
        if voiceMode { Task { try? await Task.sleep(for: .seconds(2)); await resumeHandsFree() } }
    }

    // MARK: hands free: listen, answer, read it aloud, listen again

    func enterVoiceMode() async {
        guard !busy else { return }
        voiceMode = true
        await startRecording()
    }

    /// Plays the recorded welcome, then starts listening hands free. Any touch on the microphone, the close button or a typed question cuts it short.
    func greet() async {
        guard !greeted, readAloud, !recording, !busy, turns.isEmpty else { return }
        greeted = true
        guard let url = Bundle.main.url(forResource: "greeting_hi", withExtension: "m4a"), let p = try? AVAudioPlayer(contentsOf: url) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        greetPlayer = p; syntheticVoice = true; speaking = true; phase = .speaking
        guard p.play() else { greetPlayer = nil; speaking = false; syntheticVoice = false; phase = .idle; return }
        while p.isPlaying, greetPlayer === p { try? await Task.sleep(for: .milliseconds(100)) }
        guard greetPlayer === p else { return }   // cut short by the person
        greetPlayer = nil; speaking = false; syntheticVoice = false; phase = .idle
        await enterVoiceMode()
    }

    func exitVoiceMode() {
        voiceMode = false
        stopSpeaking()
        if recording { Task { await finishRecording(cancel: true) } }
        phase = .idle
    }

    private func resumeHandsFree() async {
        guard voiceMode, !recording, !busy, !speaking else { return }
        await startRecording()
    }

    // MARK: speech out. Sarvam voice from the API, sentence by sentence. The phone's own voice only when the API voice is not available.

    func listen(_ t: AskTurn) {
        if speaking { let same = speakingTurn == t.id; stopSpeaking(); if same { return } }
        Task { await speak(turnId: t.id, route: .voiceTurn) }
    }

    private func speak(turnId: UUID, route: AskSpeaker.Route) async {
        guard let i = turns.firstIndex(where: { $0.id == turnId }) else { return }
        let t = turns[i]
        let lang = t.language ?? (language == "auto" ? L.code : language)
        let parts = t.spokenSentences ?? (t.spokenText.isEmpty ? [] : [t.spokenText])
        guard !parts.isEmpty else { if voiceMode { await resumeHandsFree() }; return }
        turns[i].notice = nil
        speaking = true; speakingTurn = turnId; speakProgress = 0; phase = .speaking; startMeter()
        let ok = await speaker.speak(parts, language: lang, route: route)
        guard speakingTurn == turnId else { return }   // stopped or replaced while it spoke
        if !ok {
            if let k = turns.firstIndex(where: { $0.id == turnId }) { turns[k].notice = L.t("ask.listen.unavailable") }
            speakLocally(t, lang: lang)
            return
        }
        spokeToEnd()
    }

    /// The phone's own voice, when it has one for the language.
    private func speakLocally(_ t: AskTurn, lang: String) {
        guard let voice = AVSpeechSynthesisVoice(language: lang == "en" ? "en-IN" : lang) else { spokeToEnd(); return }
        let text = (t.spokenSentences ?? [t.spokenText]).joined(separator: " ")
        let u = AVSpeechUtterance(string: text); u.voice = voice
        spokenLength = max(1, text.count)
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        syntheticVoice = true
        synth.speak(u)
    }

    func stopSpeaking() {
        if greetPlayer != nil { greetPlayer?.stop(); greetPlayer = nil; syntheticVoice = false }
        speaker.stop(); synth.stopSpeaking(at: .immediate)
        speaking = false; speakingTurn = nil; speakProgress = 0; syntheticVoice = false
        if !recording { stopMeter(); if phase == .speaking { phase = .idle } }
    }

    private func spokeToEnd() {
        speaking = false; speakingTurn = nil; speakProgress = 0; syntheticVoice = false
        if !recording { stopMeter() }
        phase = .idle
        if voiceMode { Task { try? await Task.sleep(for: .seconds(0.6)); await resumeHandsFree() } }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.spokeToEnd() } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in if self.speakingTurn != nil { self.speaking = false; self.speakingTurn = nil } } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance u: AVSpeechUtterance) {
        Task { @MainActor in self.speakProgress = min(1, Double(r.location + r.length) / Double(self.spokenLength)); self.level = 0.55 }
    }

    // MARK: the live level, from the real microphone meter while recording and from the player while speaking

    private func startMeter() {
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        if recording {
            level = paused ? 0 : recorder.level
            recordSeconds = Int(Date().timeIntervalSince(recordStart))
            if voiceMode && !paused { watchSilence() }
            if recordSeconds >= 90 { Task { await finishRecording(cancel: false) } }
        } else if let p = speaker.player, p.isPlaying {
            p.updateMeters()
            level = min(1, max(0, Double((p.averagePower(forChannel: 0) + 45) / 45)))
            speakProgress = p.duration > 0 ? p.currentTime / p.duration : 0
        } else if synth.isSpeaking {
            level = max(0, level * 0.82)
        }
        bars.removeFirst(); bars.append(level)
    }

    /// Hands free: send only after the person has really spoken and then stayed quiet for a good while.
    /// Speech is judged against the room's own noise floor and a short peak window, so breathing, a pause between
    /// words or a quiet voice does not end the turn. A short thought gets more time than a long one.
    private func watchSilence() {
        recent.append(level); if recent.count > 6 { recent.removeFirst() }
        let peak = recent.max() ?? 0
        floorLevel = min(max(0.02, floorLevel), 0.15)
        if !heardSpeech { floorLevel = min(floorLevel, max(0.02, peak)) }
        let threshold = max(0.10, floorLevel * 2 + 0.05)
        let now = Date()
        if peak > threshold {
            voicedTicks += 1; lastVoice = now
            if voicedTicks >= 6 { heardSpeech = true }   // about a third of a second of real speech
            silentSince = nil
        } else if heardSpeech {
            if silentSince == nil { silentSince = lastVoice ?? now }
            let spoke = Double(voicedTicks) / 20
            let gap = spoke < 2 ? 4.0 : 3.0
            if now.timeIntervalSince(silentSince!) > gap { silentSince = nil; Task { await finishRecording(cancel: false) } }
        } else if recordSeconds >= 20 {
            // nobody spoke: stop listening quietly instead of sending noise
            voiceMode = false; Task { await finishRecording(cancel: true) }
        }
    }

    private func stopMeter() { meterTimer?.invalidate(); meterTimer = nil; level = 0; bars = Array(repeating: 0, count: bars.count) }
}
