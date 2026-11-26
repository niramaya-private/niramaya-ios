import Foundation
import Observation

/// An update the doctor sent from the web app. The text is written by a doctor, sometimes drafted by the
/// assistant, and is shown as plain text only. The app never parses it and never uses it for anything else.
struct DoctorMessage: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let body: String
    let kind: String
    var status: String
    let createdAt: Date
    let sentAt: Date?
    var readAt: Date?
    /// The doctor's name as the API prints it, for example "Dr. Om Rajpal".
    let from: String?
    let agentAssisted: Bool?

    var isUnread: Bool { status != "read" }
    var when: Date { sentAt ?? createdAt }
    var sender: String? { Self.plain(from)?.nilIfEmpty }

    /// Text a doctor typed, made safe to show: control and bidirectional override characters are removed
    /// so a message cannot reorder what is on screen. Never markdown, never a link, never executed.
    static func plain(_ s: String?) -> String? {
        guard let s else { return nil }
        let bad: Set<UInt32> = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F, 0x061C]
        return String(String.UnicodeScalarView(s.unicodeScalars.filter { sc in
            if bad.contains(sc.value) { return false }
            if sc == "\n" || sc == "\t" { return true }
            return !(sc.properties.generalCategory == .control)
        }))
    }
}

private extension String { var nilIfEmpty: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self } }

/// The patient's inbox. Loads on open, on pull to refresh and every 60 seconds while the app is active.
/// Offline it keeps showing what it has. Marking read is optimistic and rolls back quietly if the server says no.
@Observable @MainActor
final class MessagesStore {
    var items: [DoctorMessage] = []
    var loaded = false
    /// The last load failed or the phone is offline: show a calm note, keep the list.
    var stale = false
    var lastLoaded: Date?

    private var poller: Task<Void, Never>?

    var unread: Int { items.filter(\.isUnread).count }
    var firstUnread: DoctorMessage? { items.first(where: \.isUnread) }

    func load(offline: Bool) async {
        #if DEBUG
        if let n = Launch.value("-fakemessages").flatMap({ Int($0) }) { items = Self.sample(n); loaded = true; stale = false; return }
        #endif
        guard !offline else { stale = true; loaded = true; return }
        do {
            let fresh = try await APIClient.shared.get("/api/patients/me/messages", as: [DoctorMessage].self)
            // A read mark still in flight must not flip back to unread under the person's finger.
            items = fresh.map { m in pendingRead.contains(m.id) ? read(m) : m }
            stale = false; lastLoaded = Date()
        } catch { stale = true }
        loaded = true
    }

    private var pendingRead: Set<String> = []
    private func read(_ m: DoctorMessage) -> DoctorMessage { var c = m; c.status = "read"; c.readAt = c.readAt ?? Date(); return c }

    func markRead(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].isUnread else { return }
        let before = items[i]
        items[i] = read(before)
        #if DEBUG
        if Launch.has("-fakemessages") { return }
        #endif
        pendingRead.insert(id)
        Task {
            defer { pendingRead.remove(id) }
            do { try await APIClient.shared.fire("POST", "/api/patients/me/messages/\(id)/read", body: Optional<Empty>.none) }
            catch { if let j = items.firstIndex(where: { $0.id == id }) { items[j] = before } }
        }
    }

    /// While the app is active: one check now, then one a minute. Cancelled when the app is not active.
    func startPolling(offline: @escaping @MainActor () -> Bool) {
        guard poller == nil else { return }
        poller = Task { [weak self] in
            while !Task.isCancelled {
                await self?.load(offline: offline())
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func stopPolling() { poller?.cancel(); poller = nil }

    func reset() { stopPolling(); items = []; loaded = false; stale = false; lastLoaded = nil }

    #if DEBUG
    /// `-fakemessages N`: N made up messages (0, 3, 100), with one very long, one in Hindi and one in Malayalam.
    static func sample(_ n: Int) -> [DoctorMessage] {
        let long = String(repeating: "Please take your medicine after food and drink plenty of water. ", count: 40)
        let bodies = ["Your glucose was high today. Please check it again before dinner.",
                      "नमस्ते, आपकी रिपोर्ट ठीक आई है। कृपया अगले सोमवार को फिर से आएं और अपनी दवाइयां समय पर लेते रहें।",
                      "നമസ്കാരം, നിങ്ങളുടെ പരിശോധനാ ഫലം വന്നിട്ടുണ്ട്. അടുത്ത ആഴ്ച ക്ലിനിക്കിൽ വരണം.",
                      long, "Hello Om,\nYour medicines:\n- Paracetamol 650 mg three times a day for 3 days\nIf you feel worse, call 112."]
        let titles = ["Check your sugar", "आपकी रिपोर्ट के बारे में", "പരിശോധനാ ഫലം",
                      "A very long title that keeps going to see what happens when a doctor writes a whole sentence into the title field of a message", "Your visit summary"]
        let kinds = ["reminder", "note", "note", "followup", "followup"]
        return (0..<n).map { i in
            DoctorMessage(id: "fake-\(i)", title: titles[i % 5] + (n > 10 ? " \(i + 1)" : ""), body: bodies[i % 5], kind: kinds[i % 5],
                          status: (i % 3 == 0 ? "sent" : "read"), createdAt: Date().addingTimeInterval(Double(-i) * 5400 - 600), sentAt: Date().addingTimeInterval(Double(-i) * 5400 - 600),
                          readAt: nil, from: i == 4 ? nil : "Dr. Om Rajpal", agentAssisted: i % 5 == 4)
        }
    }
    #endif
}
