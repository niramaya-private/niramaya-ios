import Foundation

/// One source under an answer, as POST /api/agent/run sends it.
struct AskRunSource: Decodable { let n: Int; let type: String?; let kind: String?; let label: String?; let snippet: String? }

/// The `answer` event of POST /api/agent/run for a patient. The text carries its source numbers as [1] and the API
/// has already checked every sentence against the record, translated it and cleaned a short text for speech.
struct AskRunAnswer: Decodable {
    let answer: String
    let state: String
    var sources: [AskRunSource]?
    var smallTalk: Bool?
    var refusalCode: String?
    var answerLanguage: String?
    var answerEn: String?
    var spoken: String?
    var spokenSentences: [String]?
    var draft: Bool?
    var machineTranslated: Bool?
    var timings: [String: Int]?
    var disclaimer: String?
}

enum AskRun {
    /// The API's stage names for the little chip while it works. Unknown names show a general line.
    static let tools: Set<String> = ["medicines", "next_dose", "appointments", "lab_result", "visit_summary", "record_search", "vitals_trend", "care_plan"]

    static func fill(_ t: inout AskTurn, _ a: AskRunAnswer) {
        t.language = a.answerLanguage; t.disclaimer = a.disclaimer; t.timings = a.timings
        t.spokenSentences = a.spokenSentences ?? (a.spoken.flatMap { $0.isEmpty ? nil : [$0] })
        t.translated = (a.machineTranslated ?? false) && a.answerEn != nil
        switch a.state {
        case "emergency":
            t.outcome = .emergency; t.message = a.answer
        case "refused":
            t.outcome = .refusal; t.message = a.answer; t.code = a.refusalCode
        default:
            if a.smallTalk == true { t.outcome = .smalltalk; t.message = a.answer; return }
            t.outcome = .answer
            t.sentences = AskParse.sentences(a.answer)
            t.cites = Dictionary(uniqueKeysWithValues: (a.sources ?? []).map { ("\($0.n)", AskCite(id: "\($0.n)", sourceType: $0.type ?? $0.kind ?? "record", text: $0.snippet ?? $0.label ?? "")) })
            t.draft = a.draft
            if let en = a.answerEn { t.englishSentences = AskParse.sentences(en) }
        }
    }
}
