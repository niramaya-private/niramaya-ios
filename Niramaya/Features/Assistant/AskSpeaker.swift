import AVFoundation

/// Reads an answer aloud with Sarvam speech from the API: every sentence is asked for at once, and they play in order as each one is ready,
/// so the first words start as soon as the first sentence has audio. Stopping cancels what is still being made.
@MainActor
final class AskSpeaker: NSObject, AVAudioPlayerDelegate {
    enum Route { case voiceTurn, readAloud }
    private(set) var player: AVAudioPlayer?
    private var fetches: [Task<Data?, Never>] = []
    private var runner: Task<Void, Never>?
    private var finish: CheckedContinuation<Void, Never>?
    /// Milliseconds from the request to the first sound, for the timing report.
    private(set) var firstAudioMs: Int?
    var playing: Bool { player?.isPlaying == true }

    /// Returns true when at least one sentence was played. False means the voice was not available and nothing was heard.
    func speak(_ sentences: [String], language: String, route: Route, started: @escaping () -> Void = {}) async -> Bool {
        stop()
        let parts = sentences.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return false }
        let t0 = Date()
        fetches = parts.map { text in Task { await Self.fetch(text, language) } }
        let mine = fetches
        var heard = false
        let run = Task { @MainActor in
            for f in mine {
                guard !Task.isCancelled, let wav = await f.value, !Task.isCancelled else { continue }
                self.configureSession(route)
                guard let p = try? AVAudioPlayer(data: wav) else { continue }
                p.delegate = self; p.isMeteringEnabled = true
                self.player = p
                guard p.play() else { continue }
                if !heard { heard = true; self.firstAudioMs = Int(Date().timeIntervalSince(t0) * 1000); started() }
                await withCheckedContinuation { c in self.finish = c }
                if Task.isCancelled { break }
            }
        }
        runner = run
        await run.value
        let done = heard && !run.isCancelled
        player = nil
        return done
    }

    func stop() {
        fetches.forEach { $0.cancel() }; fetches = []
        runner?.cancel(); runner = nil
        player?.stop(); player = nil
        finish?.resume(); finish = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finish?.resume(); self.finish = nil }
    }

    /// A question asked by voice is a spoken conversation, so it plays even with the silent switch on. A typed question that is read aloud
    /// follows the silent switch and mixes with other audio.
    private func configureSession(_ route: Route) {
        let s = AVAudioSession.sharedInstance()
        if route == .voiceTurn { try? s.setCategory(.playback, mode: .spokenAudio) } else { try? s.setCategory(.ambient) }
        try? s.setActive(true)
    }

    private static func fetch(_ text: String, _ language: String) async -> Data? {
        guard let r = try? await APIClient.shared.speechAudio("/api/agent/speak/stream", json: ["text": text, "language": language]), !r.pcm.isEmpty else { return nil }
        return VoiceRecorder.wav(r.pcm, rate: Double(r.rate))
    }
}
