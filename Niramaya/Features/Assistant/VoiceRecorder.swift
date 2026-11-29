import AVFoundation

/// Records the microphone as 16 kHz mono 16 bit PCM, wrapped as a WAV file, which is what the server expects.
@MainActor
final class VoiceRecorder {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var pcm = Data()
    private(set) var recording = false
    /// Paused: the microphone stays open but nothing is kept and the level reads zero.
    var paused = false
    /// 0...1 loudness for the mascot and the level bars
    var level: Double = 0
    static let rate = 16000.0

    static func permission() async -> Bool {
        await withCheckedContinuation { c in AVAudioApplication.requestRecordPermission { c.resume(returning: $0) } }
    }

    func start() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try s.setActive(true)
        pcm = Data(); paused = false
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        guard let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.rate, channels: 1, interleaved: true),
              let conv = AVAudioConverter(from: inFormat, to: outFormat) else { throw APIError(code: "AUDIO_INVALID", message: "", status: 0) }
        converter = conv
        input.installTap(onBus: 0, bufferSize: 4096, format: inFormat) { [weak self] buffer, _ in
            guard let self, let conv = self.converter else { return }
            if self.paused { DispatchQueue.main.async { self.level = 0 }; return }
            if let ch = buffer.floatChannelData?[0] {
                let n = Int(buffer.frameLength); var sum: Float = 0
                for i in 0..<n { sum += ch[i] * ch[i] }
                let rms = n > 0 ? (sum / Float(n)).squareRoot() : 0
                let lv = min(1, Double(rms) * 9)
                DispatchQueue.main.async { self.level = lv }
            }
            let cap = AVAudioFrameCount(Double(buffer.frameLength) * Self.rate / inFormat.sampleRate) + 16
            guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: cap) else { return }
            var fed = false
            var err: NSError?
            conv.convert(to: out, error: &err) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true; status.pointee = .haveData; return buffer
            }
            if err == nil, let ch = out.int16ChannelData {
                let data = Data(bytes: ch[0], count: Int(out.frameLength) * 2)
                DispatchQueue.main.async { self.pcm.append(data) }
            }
        }
        engine.prepare()
        try engine.start()
        recording = true
    }

    func stop() -> Data {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        recording = false; paused = false
        level = 0
        return Self.wav(pcm)
    }

    static func wav(_ pcm: Data, rate: Double = rate) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + pcm.count)); d.append("WAVEfmt ".data(using: .ascii)!)
        u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(UInt32(pcm.count)); d.append(pcm)
        return d
    }

    #if DEBUG
    /// The offline speech provider on the server understands this marker. Lets the simulator, which has no real voice, run a voice turn.
    static func fakeSpeech(_ text: String) -> Data {
        var b = Data("NIRAMAYA-SPEECH:".utf8); b.append(Data(text.utf8)); b.append(0)
        if b.count < 48000 { b.append(Data(count: 48000 - b.count)) }
        return wav(b)
    }
    #endif
}
