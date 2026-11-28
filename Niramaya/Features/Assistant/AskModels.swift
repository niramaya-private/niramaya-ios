import Foundation
import Observation

struct AskCite: Identifiable, Codable, Equatable { let id: String; let sourceType: String; let text: String }

struct AskSentence: Identifiable, Codable, Equatable {
    var id = UUID()
    let text: String
    let cites: [String]
    /// The English the translation came from, when the API translated the sentence.
    var original: String?
}

/// One thing the assistant did on the way to the answer (the API names them: plan, index, retrieve, verify, answer, gate).
struct AskStep: Identifiable, Codable, Equatable { let id: String; var done = false }

struct AskTurn: Identifiable, Codable, Equatable {
    enum Outcome: String, Codable { case streaming, answer, smalltalk, refusal, emergency, error }
    var id = UUID()
    var question: String
    var viaVoice = false
    var createdAt = Date()
    var sentences: [AskSentence] = []
    var cites: [String: AskCite] = [:]
    var outcome: Outcome = .streaming
    var message: String?
    var trimmed = false
    var translated = false
    /// The language the answer came back in (the API resolves "auto").
    var language: String?
    var disclaimer: String?
    var steps: [AskStep] = []
    var code: String?
    /// An honest note under the answer, for example when reading aloud is not possible.
    var notice: String?
    /// Server audio for a voice turn. Kept for this session only, never written to disk.
    var audio: Data?

    enum CodingKeys: String, CodingKey { case id, question, viaVoice, createdAt, sentences, cites, outcome, message, trimmed, translated, language, disclaimer, steps, code, notice }

    /// Everything the assistant would say aloud.
    var spokenText: String { sentences.isEmpty ? (message ?? "") : sentences.map(\.text).joined(separator: " ") }
    var hasEnglish: Bool { translated && sentences.contains { $0.original != nil } }

    /// Citation ids in the order they first appear in the answer, so the badges read 1, 2, 3.
    var citeOrder: [String] {
        var seen: [String] = []
        for s in sentences { for c in s.cites where !seen.contains(c) { seen.append(c) } }
        return seen
    }
}

struct AskConversation: Identifiable, Codable, Equatable {
    var id = UUID()
    var turns: [AskTurn]
    var updatedAt = Date()
    var title: String { turns.first { !$0.question.isEmpty }?.question ?? "" }
}

/// Earlier conversations, kept on this phone only (the API keeps the audit trail, not a chat history).
/// One file per signed in person, in Application Support with file protection, wiped on sign out.
@Observable @MainActor
final class AskHistory {
    static let shared = AskHistory()
    private(set) var all: [AskConversation] = []
    private var userId: String?
    private var loadedFor: String?

    private func url(_ id: String) -> URL? {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        return dir.appendingPathComponent("ask-history-\(id.filter { $0.isLetter || $0.isNumber || $0 == "-" }).json")
    }

    func load(for id: String?) {
        let key = id ?? "me"
        guard loadedFor != key else { return }
        userId = key; loadedFor = key
        guard let u = url(key), let d = try? Data(contentsOf: u), let c = try? JSONDecoder.history.decode([AskConversation].self, from: d) else { all = []; return }
        all = c.sorted { $0.updatedAt > $1.updatedAt }
    }

    func upsert(_ c: AskConversation) {
        guard !c.turns.isEmpty else { return }
        var c = c; c.updatedAt = Date()
        if let i = all.firstIndex(where: { $0.id == c.id }) { all[i] = c } else { all.insert(c, at: 0) }
        all.sort { $0.updatedAt > $1.updatedAt }
        persist()
    }

    func remove(_ id: UUID) { all.removeAll { $0.id == id }; persist() }
    func restore(_ c: AskConversation) { all.append(c); all.sort { $0.updatedAt > $1.updatedAt }; persist() }

    #if DEBUG
    func seed(_ c: [AskConversation]) { all = c; loadedFor = "debug" }
    #endif

    private func persist() {
        guard let key = userId, let u = url(key), let d = try? JSONEncoder.history.encode(all) else { return }
        try? d.write(to: u, options: [.atomic, .completeFileProtection])
    }

    /// Sign out: the files go, the list empties.
    nonisolated static func wipe() {
        guard let dir = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for f in files where f.lastPathComponent.hasPrefix("ask-history-") { try? FileManager.default.removeItem(at: f) }
        Task { @MainActor in shared.all = []; shared.loadedFor = nil }
    }
}

private extension JSONDecoder {
    static let history: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
private extension JSONEncoder {
    static let history: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
}
