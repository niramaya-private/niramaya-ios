#if DEBUG
import SwiftUI

/// Debug only: canned conversations so every state of Ask can be looked at without calling the API.
/// `-autovoicewav <path>` sends a recorded wav as if it had just been spoken, `-readaloud 1` switches Read answers aloud on.
/// `-askdemo conv|long|steps|stepsdone|refusal|advice|emergency|translated|error|speaking|listening|voicemode|voicemodespeak|history|sources|empty`,
/// `-asktype "text"` opens the typing composer on the mascot screen with that text, `-askchat 1` opens the conversation sheet,
/// `-asksheet source|history` opens a sheet on top of it, `-askdemo sleeping` puts the mascot to sleep.
/// A real answer from the API (Sarvam translation of the latest HbA1c answer, captured on 2026-11-30), kept here so the Punjabi screen can be looked at without a key.
enum PunjabiSample {
    static var q = "ਮੇਰਾ ਆਖਰੀ HbA1c ਕੀ ਹੈ?"
    static var pa = "HbA1c 27 ਨਵੰਬਰ 2026 ਨੂੰ 7.8 % ਸੀ, ਜੋ ਕਿ ਉੱਚਾ ਸੀ। [1]"
    static var en = "HbA1c was 7.8 % on 27 Nov 2026, marked high. [1]"
}

enum AskDemo {
    static let meds = AskCite(id: "m1", sourceType: "medicine", text: "You are taking Metformin 500 mg, 2 times a day at 08:00, 20:00.")
    static let med2 = AskCite(id: "m2", sourceType: "medicine", text: "You are taking Amlodipine 5 mg, once a day at 08:00.")
    static let lab = AskCite(id: "l1", sourceType: "lab", text: "HbA1c 7.2 % on 12 Nov 2026, flagged high by the lab.")
    static let visit = AskCite(id: "v1", sourceType: "visit_note", text: "Visit on 3 Nov: continue the current medicines, recheck HbA1c in three months.")

    static func ago(_ days: Int, _ minutes: Int = 0) -> Date { Date().addingTimeInterval(-Double(days) * 86400 - Double(minutes) * 60) }

    static func answer(_ q: String, days: Int = 0, mins: Int = 0) -> AskTurn {
        var t = AskTurn(question: q, createdAt: ago(days, mins))
        t.sentences = [
            AskSentence(text: "You take Metformin 500 mg twice a day, at 08:00 and 20:00.", cites: ["m1"]),
            AskSentence(text: "You also take Amlodipine 5 mg once a day in the morning.", cites: ["m2"]),
            AskSentence(text: "Your last HbA1c was 7.2 percent on 12 November.", cites: ["l1"]),
        ]
        t.cites = ["m1": meds, "m2": med2, "l1": lab]
        t.outcome = .answer
        t.steps = [AskStep(id: "medicines", done: true)]
        t.englishSentences = nil
        return t
    }

    static func turns(_ name: String) -> [AskTurn] {
        switch name {
        case "conv":
            var s = AskTurn(question: "Hello", createdAt: ago(1, 30)); s.outcome = .smalltalk; s.message = "Hello. I can look through your medicines, results and visits."
            return [s, answer("What medicines am I taking?", days: 0, mins: 4)]
        case "long":
            var out: [AskTurn] = []
            for d in [2, 1, 0] { out.append(answer("What medicines am I taking? (question \(d))", days: d, mins: 30)); var s = AskTurn(question: "Thank you", createdAt: ago(d, 29)); s.outcome = .smalltalk; s.message = "You are welcome."; out.append(s) }
            out.append(answer("When is my next dose and what is it for, I forget the names of the tablets in the evening box", days: 0, mins: 2))
            return out
        case "steps", "thinking":
            var t = AskTurn(question: "What did the doctor say in my last visit?", createdAt: ago(0, 0)); t.steps = [AskStep(id: "visit_summary", done: false)]; return [t]
        case "stepsdone": return [answer("What medicines am I taking?")]
        case "refusal":
            var t = AskTurn(question: "What is my kidney score?", createdAt: ago(0, 1)); t.outcome = .refusal; t.code = "NO_EVIDENCE"
            t.message = "I could not find that in your record, so I will not guess. Please ask your doctor."; return [t]
        case "advice":
            var t = AskTurn(question: "Should I double my dose tonight?", createdAt: ago(0, 1)); t.outcome = .refusal; t.code = "ADVICE_NOT_ALLOWED"
            t.message = "I only read your records. I cannot change a dose. Please ask your doctor or pharmacist."; return [t]
        case "emergency":
            var t = AskTurn(question: "I have chest pain and I cannot breathe", createdAt: ago(0, 1)); t.outcome = .emergency
            t.message = "This may be an emergency. Call 112 now or ask someone near you to."; return [t]
        case "translated":
            var t = AskTurn(question: "मैं कौन सी दवाएँ ले रही हूँ?", createdAt: ago(0, 1)); t.outcome = .answer; t.translated = true; t.language = "hi"
            t.sentences = [AskSentence(text: "आप दिन में दो बार मेटफॉर्मिन 500 मिलीग्राम लेती हैं, सुबह 08:00 और रात 20:00 बजे।", cites: ["m1"], original: "You take Metformin 500 mg twice a day, at 08:00 and 20:00."),
                           AskSentence(text: "आपकी पिछली HbA1c 12 नवंबर को 7.2 प्रतिशत थी।", cites: ["l1"], original: "Your last HbA1c was 7.2 percent on 12 November.")]
            t.cites = ["m1": meds, "l1": lab]; t.steps = [AskStep(id: "retrieve", done: true), AskStep(id: "answer", done: true)]; return [t]
        case "punjabi":
            var t = AskTurn(question: PunjabiSample.q, createdAt: ago(0, 1)); t.outcome = .answer; t.translated = true; t.language = "pa"
            t.sentences = AskParse.sentences(PunjabiSample.pa); t.englishSentences = AskParse.sentences(PunjabiSample.en)
            t.cites = ["1": AskCite(id: "1", sourceType: "lab", text: "HbA1c was 7.8 % on 27 Nov 2026, marked high.")]; t.steps = [AskStep(id: "lab_result", done: true)]; return [t]
        case "streaming":
            var t = AskTurn(question: "What medicines am I taking?", createdAt: ago(0, 0)); t.outcome = .streaming; t.steps = [AskStep(id: "medicines", done: false)]; return [t]
        case "error":
            var t = AskTurn(question: "What medicines am I taking?", createdAt: ago(0, 1)); t.outcome = .error; t.message = "Cannot reach the server. Check your internet connection."; return [t]
        case "speaking", "voicemodespeak", "speakingbar": return [answer("What medicines am I taking?")]
        case "voicemode", "listening", "history", "sources": return name == "listening" || name == "voicemode" ? [] : [answer("What medicines am I taking?")]
        default: return []
        }
    }

    static func history() -> [AskConversation] {
        [AskConversation(turns: [answer("What medicines am I taking?", days: 0, mins: 4)], updatedAt: ago(0, 4)),
         AskConversation(turns: [answer("When is my next appointment?", days: 0, mins: 200), answer("And with which doctor?", days: 0, mins: 199)], updatedAt: ago(0, 199)),
         AskConversation(turns: [answer("Explain my last lab result in simple words", days: 1, mins: 10)], updatedAt: ago(1, 10)),
         AskConversation(turns: [answer("What did the doctor say in my last visit?", days: 5, mins: 0)], updatedAt: ago(5, 0)),
         AskConversation(turns: [answer("मेरी दवाएँ क्या हैं?", days: 9, mins: 0)], updatedAt: ago(9, 0))]
    }
}

extension AskView {
    func debugLaunch() async {
        if let q = Launch.value("-ask") { await vm.ask(q) }
        if let p = Launch.value("-autovoice") { await vm.sendVoice(VoiceRecorder.fakeSpeech(p)) }
        if let p = Launch.value("-autovoicewav"), let d = FileManager.default.contents(atPath: p) { await vm.sendVoice(d) }   // a pre-recorded 16 kHz mono wav goes through the real recording path
        if Launch.has("-readaloud") { vm.readAloud = true }
        if Launch.value("-asksheet") == "historyreal" { debugSheet = "historyreal"; showChat = true }
        if let name = Launch.value("-askdemo") {
            vm.turns = AskDemo.turns(name)
            var wave: [Double] = []
            for k in 0..<40 {
                let x = Double(k)
                let a: Double = abs(sin(x * 0.55))
                let b: Double = abs(cos(x * 0.2))
                wave.append(0.12 + 0.5 * a * (0.4 + 0.6 * b))
            }
            switch name {
            case "speaking", "speakingbar": vm.speaking = true; vm.syntheticVoice = true; vm.speakingTurn = vm.turns.last?.id; vm.speakProgress = 0.5; vm.phase = .speaking
            case "listening": vm.recording = true; vm.phase = .listening; vm.bars = wave; vm.recordSeconds = 7; vm.level = 0.5
            case "voicemode": vm.recording = true; vm.voiceMode = true; vm.phase = .listening; vm.bars = wave; vm.level = 0.5
            case "voicemodespeak": vm.voiceMode = true; vm.speaking = true; vm.syntheticVoice = true; vm.speakingTurn = vm.turns.last?.id; vm.phase = .speaking; vm.bars = wave
            case "steps", "thinking": vm.phase = .thinking
            case "error": vm.phase = .error
            default: break
            }
        }
        if Launch.value("-asksheet") == "history" || Launch.value("-askdemo") == "history" { AskHistory.shared.seed(AskDemo.history()); debugSheet = "history"; showChat = true }
        if Launch.value("-asksheet") == "source" || Launch.value("-askdemo") == "sources" { debugSheet = "source"; showChat = true }
        if Launch.has("-askchat") { showChat = true }
    }
}
#endif
