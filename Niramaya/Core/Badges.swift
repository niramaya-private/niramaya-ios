import Foundation
import Observation

/// The numbers behind the tab bar and the rows that say "something needs you": GET /api/me/badges.
/// Zero is shown as nothing. A failed read keeps the last numbers.
struct Badges: Decodable, Equatable {
    var threadsUnread = 0, tasksOpen = 0, tasksOverdue = 0, refillsOpen = 0, appointmentsPending = 0
    /// Conversations and system items counted apart (older servers omit them: 0).
    var messagesUnread = 0, notificationsUnread = 0
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        func n(_ k: String) -> Int { (try? c.decode(Int.self, forKey: AnyKey(stringValue: k)!)) ?? 0 }
        threadsUnread = n("threadsUnread"); tasksOpen = n("tasksOpen"); tasksOverdue = n("tasksOverdue"); refillsOpen = n("refillsOpen"); appointmentsPending = n("appointmentsPending")
        messagesUnread = n("messagesUnread"); notificationsUnread = n("notificationsUnread")
    }
}

@Observable @MainActor
final class BadgeStore {
    var value = Badges()
    private var poller: Task<Void, Never>?

    func refresh() async {
        if let b = try? await APIClient.shared.get("/api/me/badges", as: Badges.self) { value = b }
    }

    /// A pushed set of counts (from RealtimeClient). Polling stays as the fallback while the socket is down.
    func apply(_ b: Badges) { value = b }

    func startPolling(offline: @escaping @MainActor () -> Bool) {
        guard poller == nil else { return }
        poller = Task { [weak self] in
            while !Task.isCancelled {
                if !offline() { await self?.refresh() }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
    func stopPolling() { poller?.cancel(); poller = nil }
    func reset() { stopPolling(); value = Badges() }
}
