import Foundation
import Observation

// Conversations (patient and doctor talking) and notifications (the system telling the patient something) are two
// different things on the API: /api/me/messages and /api/me/notifications. This file holds the models, the calls and
// the store for both. The words of a notification are written here from its kind, never taken from the server.

/// The other person in a conversation.
struct Counterpart: Decodable, Hashable { let id: String; let name: String?; let role: String }

/// One line in a conversation.
struct ConversationMessage: Decodable, Identifiable, Hashable {
    let id: String
    let sender: String
    let body: String
    let createdAt: Date
    var readAt: Date?
    var fromDoctor: Bool { sender == "doctor" }
}

/// One row of GET /api/me/messages. `threadId` is the other person's id.
struct ConversationSummary: Decodable, Identifiable, Hashable {
    let threadId: String
    let counterpart: Counterpart
    var lastMessage: ConversationMessage?
    var unread: Int
    var id: String { threadId }
}

struct NotificationTarget: Decodable, Hashable { let screen: String; let id: String }

/// A system item: a doctor update, an appointment answer, a refill decision, a task. Not a conversation.
struct AppNotification: Decodable, Identifiable, Hashable {
    let id: String
    let kind: String
    let params: [String: String]
    let target: NotificationTarget?
    let createdAt: Date
    var readAt: Date?
    var unread: Bool

    /// The decoder turns snake case keys into camel case everywhere, dictionary keys included.
    private func p(_ k: String) -> String? { params[k] ?? params[JSON.camel(k)] }

    private var when: String {
        guard let s = p("starts_at"), let d = JSON.parseDate(s) else { return "" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(L.locale))
    }

    /// The sentence, in the person's language. An unknown kind (a newer server) gets a plain generic line.
    var text: String {
        let who = p("who") ?? (kind == "appointment_moved" ? nil : p("from")) ?? ""
        switch kind {
        case "appointment_moved":
            let old = p("from").flatMap(JSON.parseDate).map { $0.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(L.locale)) } ?? ""
            return old.isEmpty ? L.t("notif.kind.appointment_moved_short", who, when) : L.t("notif.kind.appointment_moved", who, old, when)
        case "prescription_signed": return L.t("notif.kind.prescription_signed", who, p("number") ?? "")
        case "result_released": return L.t("notif.kind.result_released", who, p("analyte") ?? "")
        case "doctor_update": return L.t("notif.kind.doctor_update", who, p("title") ?? "")
        case "refill_decided": return L.t("notif.kind.refill_decided", who, p("medicine") ?? "")
        case "appointment_confirmed", "appointment_declined", "appointment_rescheduled", "appointment_cancelled", "appointment_booked":
            return L.t("notif.kind.\(kind)", who, when)
        case "task_assigned": return L.t("notif.kind.task_assigned", who, p("title") ?? "")
        case "referral_update": return L.t("notif.kind.referral_update")
        case "summary_released": return L.t("notif.kind.summary_released")
        default: return L.t("notif.kind.other")
        }
    }
}

private struct SendBody: Encodable { let body: String }
private struct Marked: Decodable { let marked: Int? }

extension APIClient {
    func conversations() async throws -> [ConversationSummary] { try await get("/api/me/messages", as: [ConversationSummary].self) }
    func conversation(_ threadId: String, limit: Int = 50) async throws -> [ConversationMessage] {
        try await get("/api/me/messages/\(threadId)?limit=\(limit)", as: [ConversationMessage].self)
    }
    func sendConversationMessage(_ threadId: String, body: String) async throws -> ConversationMessage { try await post("/api/me/messages/\(threadId)", SendBody(body: body)) }
    func markConversationRead(_ threadId: String) async { let _: Marked? = try? await post("/api/me/messages/\(threadId)/read") }

    func notifications(unreadOnly: Bool = false, limit: Int = 50) async throws -> [AppNotification] {
        try await get("/api/me/notifications?limit=\(limit)\(unreadOnly ? "&unread=true" : "")", as: [AppNotification].self)
    }
    func markNotificationRead(_ id: String) async throws { try await fire("POST", "/api/me/notifications/\(id)/read", body: Optional<Empty>.none) }
    func markAllNotificationsRead() async throws { try await fire("POST", "/api/me/notifications/read-all", body: Optional<Empty>.none) }
}

/// The patient's notifications. Loads on demand; the RealtimeClient feeds new ones in the moment they are created.
@Observable @MainActor
final class NotificationsStore {
    var items: [AppNotification] = []
    var loaded = false
    var failed = false
    var unread: Int { items.filter(\.unread).count }

    func load() async {
        #if DEBUG
        if DebugFakes.notifs { if items.isEmpty { items = DebugFakes.notifications }; loaded = true; failed = false; return }
        #endif
        do { items = try await APIClient.shared.notifications(); failed = false } catch { failed = true }
        loaded = true
    }

    func apply(_ n: AppNotification) {
        items.removeAll { $0.id == n.id }
        items.insert(n, at: 0)
    }

    func markRead(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].unread else { return }
        let before = items[i]
        items[i].unread = false; items[i].readAt = Date()
        Task { do { try await APIClient.shared.markNotificationRead(id) } catch { if let j = items.firstIndex(where: { $0.id == id }) { items[j] = before } } }
    }

    func markAllRead() {
        let before = items
        items = items.map { var c = $0; c.unread = false; c.readAt = c.readAt ?? Date(); return c }
        Task { do { try await APIClient.shared.markAllNotificationsRead() } catch { items = before } }
    }

    func reset() { items = []; loaded = false; failed = false }
}
