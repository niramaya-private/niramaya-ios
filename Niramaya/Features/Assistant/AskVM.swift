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

@Observable @MainActor
final class AskVM: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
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
    var language: String = UserDefaults.standard.string(forKey: AskLanguage.key) ?? "auto" {
        didSet { UserDefaults.standard.set(language, forKey: AskLanguage.key) }
    }

    private let recorder = VoiceRecorder()
    private var player: AVAudioPlayer?
    private let synth = AVSpeechSynthesizer()
    private var meterTimer: Timer?
    private var recordStart = Date()
    private var heardSpeech = false
    private var silentSince: Date?
    private var onEmergency: ((String) -> Void)?
    private var spokenLength = 1

    override init() { super.init(); synth.delegate = self }

    func bind(emergency: @escaping (String) -> Void) { onEmergency = emergency }

    // MARK: conversations

    func newConversation() {
        stopSpeaking(); if recording { Task { await finishRecording(cancel: true) } }
        turns = []; conversationId = UUID(); phase = .idle
    }

    func open(_ c: AskConversation) {
        stopSpeaking()
        turns = c.turns; conversationId = c.id; phase = .idle
    }

    private func save() {
        let done = turns.filter { $0.outcome != .streaming && !$0.question.isEmpty }
        AskHistory.shared.upsert(AskConversation(id: conversationId, turns: done))
    }

    // MARK: text, streamed from /api/patients/me/ask

    func ask(_ q: String, voice: Bool = false) async {
        let text = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2, !busy else { return }
        busy = true; phase = .thinking; Haptic.light()
        defer { busy = false }
        turns.append(AskTurn(question: text, viaVoice: voice))
        let i = turns.count - 1
        do {
            for try await ev in await APIClient.shared.stream("/api/patients/me/ask", body: ["question": text, "language": language]) {
                apply(ev, to: i)
            }
            if turns[i].outcome == .streaming { turns[i].outcome = turns[i].sentences.isEmpty ? .error : .answer }
        } catch {
            turns[i].outcome = .error
            turns[i].message = (error as? APIError).map { L.error($0.code, fallback: $0.message.isEmpty ? L.t("error.generic") : $0.message) } ?? error.localizedDescription
        }
        finishSteps(i)
        settle(turns[i])
        save()
    }

    /// Ask the same question again after an error.
    func retry(_ t: AskTurn) async {
        guard let i = turns.firstIndex(where: { $0.id == t.id }), !busy else { return }
        let q = t.question; turns.remove(at: i)
        await ask(q, voice: t.viaVoice)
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
                turns[i].sentences.append(AskSentence(text: t, cites: (obj["cites"] as? [Any])?.map { "\($0)" } ?? [], original: obj["original"] as? String))
                if phase != .speaking { phase = .thinking }
            }
        case "citations":
            for (k, v) in (obj["items"] as? [String: Any]) ?? [:] {
                if let d = v as? [String: Any] { turns[i].cites[k] = AskCite(id: k, sourceType: d["source_type"] as? String ?? "", text: d["text"] as? String ?? "") }
            }
        case "done":
            turns[i].outcome = .answer; turns[i].trimmed = obj["trimmed"] as? Bool ?? false; turns[i].disclaimer = obj["disclaimer"] as? String
            turns[i].translated = obj["translated"] as? Bool ?? false; turns[i].language = obj["language"] as? String
        case "smalltalk": turns[i].outcome = .smalltalk; turns[i].message = obj["message"] as? String; turns[i].language = obj["language"] as? String; finishSteps(i)
        case "refusal": turns[i].outcome = .refusal; turns[i].code = obj["code"] as? String; turns[i].message = obj["message"] as? String; turns[i].disclaimer = obj["disclaimer"] as? String
        case "emergency": turns[i].outcome = .emergency; turns[i].message = obj["message"] as? String
        case "error": turns[i].outcome = .error; turns[i].message = (obj["code"] as? String).map { L.error($0, fallback: obj["message"] as? String ?? "") } ?? obj["message"] as? String
        default: break
        }
    }

    private func finishSteps(_ i: Int) { for k in turns[i].steps.indices { turns[i].steps[k].done = true } }

    private func settle(_ t: AskTurn) {
        switch t.outcome {
        case .emergency: phase = .idle; Haptic.warning(); onEmergency?(t.question)
        case .error: phase = .error
        case .refusal: phase = .idle
        default: phase = .idle; Haptic.success()
        }
        if voiceMode, t.outcome != .emergency { Task { await speakInVoiceMode(t) } }
    }

    // MARK: voice. Hold to talk and let go, or tap to start and tick to send. Nothing listens until the person touches a button.

    func startRecording() async {
        guard !recording, !busy else { return }
        stopSpeaking()
        guard await VoiceRecorder.permission() else { turns.append(AskTurn(question: "", outcome: .error, message: L.t("voice.no_permission"))); phase = .error; voiceMode = false; return }
        do {
            try recorder.start()
            recording = true; paused = false; phase = .listening; recordStart = Date(); recordSeconds = 0
            heardSpeech = false; silentSince = nil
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

    func sendVoice(_ wav: Data) async {
        busy = true; phase = .thinking
        turns.append(AskTurn(question: L.t("voice.heard_placeholder"), viaVoice: true))
        let i = turns.count - 1
        do {
            let r: VoiceResult = try await APIClient.shared.multipart("/api/voice/turn", fields: ["language": language], file: ("audio", "q.wav", "audio/wav", wav))
            turns[i].question = r.transcript
            fill(&turns[i], from: r.answer)
            busy = false
            finishSteps(i)
            if let b64 = r.audioWavBase64, let d = Data(base64Encoded: b64) { turns[i].audio = d; play(d, turn: turns[i].id) }
            else {
                if r.audioError != nil { turns[i].notice = L.t("ask.listen.unavailable") }
                settle(turns[i])
            }
            if turns[i].outcome == .emergency { settle(turns[i]) }
            save()
        } catch let e as APIError where e.code == "STT_UNAVAILABLE" || e.code == "NETWORK_ERROR" {
            turns.removeLast(); busy = false
            if e.code == "STT_UNAVAILABLE", let text = await AppleSpeech.transcribe(wav), !text.isEmpty { await ask(text, voice: true) }
            else { turns.append(AskTurn(question: "", outcome: .error, message: e.errorDescription)); phase = .error }
        } catch {
            turns[i].outcome = .error; turns[i].message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            busy = false; phase = .error
        }
        busy = false
        if voiceMode, !speaking, phase != .speaking, recording == false, turns.last?.outcome == .error { try? await Task.sleep(for: .seconds(2)); await resumeHandsFree() }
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

    // MARK: hands free: listen, answer, read it aloud, listen again

    func enterVoiceMode() async {
        guard !busy else { return }
        voiceMode = true
        await startRecording()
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

    private func speakInVoiceMode(_ t: AskTurn) async {
        if t.audio != nil { return }   // the server audio is already playing and resumes the loop when it ends
        if !t.spokenText.isEmpty { listen(t) } else { await resumeHandsFree() }
        if !speaking { try? await Task.sleep(for: .seconds(1.5)); await resumeHandsFree() }
    }

    // MARK: speech out. Server audio when a voice turn returned it, otherwise the phone's own voice.

    func listen(_ t: AskTurn) {
        if speaking { let same = speakingTurn == t.id; stopSpeaking(); if same { return } }
        if let a = t.audio { play(a, turn: t.id); return }
        guard let i = turns.firstIndex(where: { $0.id == t.id }) else { return }
        let lang = t.language ?? (language == "auto" ? L.code : language)
        let voice = AVSpeechSynthesisVoice(language: lang == "en" ? "en-IN" : lang)
        guard voice != nil else { turns[i].notice = L.t("ask.listen.unavailable"); Haptic.warning(); return }
        turns[i].notice = nil
        let text = t.spokenText
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        spokenLength = max(1, text.count)
        speaking = true; speakingTurn = t.id; speakProgress = 0; phase = .speaking
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        synth.speak(u); startMeter()
    }

    private func play(_ d: Data, turn: UUID) {
        try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(data: d); player?.delegate = self; player?.isMeteringEnabled = true
        guard player?.play() == true else { phase = .idle; return }
        speaking = true; speakingTurn = turn; speakProgress = 0; phase = .speaking; startMeter()
    }

    func stopSpeaking() {
        player?.stop(); synth.stopSpeaking(at: .immediate)
        speaking = false; speakingTurn = nil; speakProgress = 0
        if !recording { stopMeter(); if phase == .speaking { phase = .idle } }
    }

    private func spokeToEnd() {
        speaking = false; speakingTurn = nil; speakProgress = 0
        if !recording { stopMeter() }
        phase = .idle
        if voiceMode { Task { try? await Task.sleep(for: .seconds(0.6)); await resumeHandsFree() } }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { Task { @MainActor in self.spokeToEnd() } }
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
        } else if let p = player, p.isPlaying {
            p.updateMeters()
            level = min(1, max(0, Double((p.averagePower(forChannel: 0) + 45) / 45)))
            speakProgress = p.duration > 0 ? p.currentTime / p.duration : 0
        } else if synth.isSpeaking {
            level = max(0, level * 0.82)
        }
        bars.removeFirst(); bars.append(level)
    }

    /// Hands free: once the person has spoken and then gone quiet, send what was said.
    private func watchSilence() {
        if level > 0.12 { heardSpeech = true; silentSince = nil }
        else if heardSpeech {
            if silentSince == nil { silentSince = Date() }
            else if Date().timeIntervalSince(silentSince!) > 1.6 { silentSince = nil; Task { await finishRecording(cancel: false) } }
        }
    }

    private func stopMeter() { meterTimer?.invalidate(); meterTimer = nil; level = 0; bars = Array(repeating: 0, count: bars.count) }
}
