import Foundation
import Observation

/// What the server pushed on /api/ws/me, already decoded. Views react to these instead of polling.
enum RealtimeEvent {
    case messageNew(MessageNew)
    case messageRead(MessageRead)
    case badge(Badges)
    case appointment(AppointmentUpdate)
    case notification(AppNotification)
    /// The doctor signed a prescription, released a result, answered a refill or changed a task: refetch what shows it.
    case prescriptionUpdate, resultUpdate, refillUpdate, taskUpdate
    /// The socket was down and may have missed frames (a reconnect, or the server could not replay): refetch what is on screen.
    case resync
}

struct MessageNew: Decodable, Hashable {
    let threadId: String      // the doctor's id
    let messageId: String
    let sender: String
    let preview: String       // at most 80 characters
    let createdAt: Date
    let unread: Int           // unread in that thread after this message
}
struct MessageRead: Decodable, Hashable { let threadId: String; let reader: String; let marked: Int; let readAt: Date }
struct AppointmentUpdate: Decodable, Hashable { let appointmentId: String; let status: String; let confirmation: String; let startsAt: Date }

/// One WebSocket to /api/ws/me for the signed in patient. Thin: it only receives frames and hands them to the app.
/// - Reconnects with backoff and resumes with after_seq, so frames missed in a gap are replayed.
/// - Closed while the app is in the background, opened again (and a `resync` sent) when it comes back.
/// - A 4401 close (token expired) refreshes the session and reconnects at once; 4403 stops for good.
/// Views bind to `badge`, `messageTick`/`lastMessage`, `status`, or iterate `events()`.
@Observable @MainActor
final class RealtimeClient {
    enum Status { case idle, connecting, open, reconnecting }

    private(set) var status: Status = .idle
    /// The newest counts the server pushed. Zero values until the first frame; BadgeStore.apply mirrors it when attached.
    private(set) var badge = Badges()
    private(set) var lastMessage: MessageNew?
    /// Goes up by one on every message.new, so a view can `.onChange(of: realtime.messageTick)`.
    private(set) var messageTick = 0
    private(set) var recentMessages: [MessageNew] = []   // newest last, at most 20

    var badgeStore: BadgeStore?
    var notifications: NotificationsStore?

    private var task: URLSessionWebSocketTask?
    private var loop: Task<Void, Never>?
    private var pinger: Task<Void, Never>?
    private var lastSeq: Int?
    private var attempt = 0
    private var wanted = false
    private var hasConnectedBefore = false
    private var continuations: [UUID: AsyncStream<RealtimeEvent>.Continuation] = [:]

    /// Frames as they arrive. Each call is an independent subscription that ends when its task is cancelled.
    func events() -> AsyncStream<RealtimeEvent> {
        AsyncStream { c in
            let id = UUID()
            continuations[id] = c
            c.onTermination = { [weak self] _ in Task { @MainActor in self?.continuations[id] = nil } }
        }
    }

    // MARK: lifecycle

    /// Call after sign in and when the app becomes active.
    func start() {
        guard !wanted || loop == nil else { return }
        wanted = true
        loop = Task { [weak self] in await self?.run() }
    }

    /// Call when the app goes to the background (the socket would be killed anyway) and on sign out.
    func stop() {
        wanted = false
        loop?.cancel(); loop = nil
        pinger?.cancel(); pinger = nil
        task?.cancel(with: .goingAway, reason: nil); task = nil
        status = .idle
    }

    func reset() { stop(); lastSeq = nil; attempt = 0; hasConnectedBefore = false; badge = Badges(); lastMessage = nil; recentMessages = [] }

    // MARK: connection

    private func url(token: String) -> URL? {
        guard var c = URLComponents(url: Config.baseURL, resolvingAgainstBaseURL: true) else { return nil }
        c.scheme = (c.scheme == "https") ? "wss" : "ws"
        c.path = "/api/ws/me"
        var q = [URLQueryItem(name: "token", value: token)]
        if let s = lastSeq { q.append(URLQueryItem(name: "after_seq", value: String(s))) }
        c.queryItems = q
        return c.url
    }

    private func run() async {
        while wanted, !Task.isCancelled {
            guard let token = Keychain.get("access"), let u = url(token: token) else { return }   // signed out
            status = hasConnectedBefore ? .reconnecting : .connecting
            let ws = URLSession.shared.webSocketTask(with: u)
            task = ws
            ws.resume()
            let closeCode = await read(ws)
            pinger?.cancel()
            guard wanted, !Task.isCancelled else { return }
            switch closeCode {
            case 4403: status = .idle; wanted = false; return                       // wrong role: retrying cannot help
            case 4401:                                                              // token expired or invalid: renew, then straight back
                if await APIClient.shared.renewSession() { attempt = 0; continue }
                status = .idle; wanted = false; return
            case 4429, 4408: try? await Task.sleep(for: .seconds(30))              // told to slow down
            default:
                status = .reconnecting
                let base = min(15.0, 0.5 * pow(2, Double(attempt)))
                attempt += 1
                try? await Task.sleep(for: .seconds(base + Double.random(in: 0...(base / 4))))
            }
        }
    }

    /// Reads until the socket closes. Returns the close code (0 when it dropped without one).
    private func read(_ ws: URLSessionWebSocketTask) async -> Int {
        pinger = Task { [weak ws] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                try? await ws?.send(.string("ping"))
            }
        }
        while !Task.isCancelled {
            do {
                let msg = try await ws.receive()
                let data: Data
                switch msg { case .string(let s): data = Data(s.utf8); case .data(let d): data = d; @unknown default: continue }
                handle(data)
            } catch {
                return Int(ws.closeCode.rawValue)
            }
        }
        return 0
    }

    // MARK: frames

    private func handle(_ raw: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any], let type = obj["type"] as? String else { return }
        let seq = obj["seq"] as? Int
        let dataObj = obj["data"] ?? [:]
        let payload = (try? JSONSerialization.data(withJSONObject: dataObj)) ?? Data()
        switch type {
        case "pong": return
        case "hello":
            // The server's counter went backwards: it restarted. Count from its new value or every later frame looks old.
            if let s = seq, let last = lastSeq, s < last { lastSeq = s } else if lastSeq == nil { lastSeq = seq }
            status = .open; attempt = 0
            let resync = ((dataObj as? [String: Any])?["resync"] as? Bool) ?? false
            if hasConnectedBefore || resync { emit(.resync) }
            hasConnectedBefore = true
            return
        default: break
        }
        if let s = seq {
            if let last = lastSeq, s <= last { return }   // already seen (replay overlap)
            lastSeq = s
        }
        let d = JSON.decoder
        switch type {
        case "message.new":
            if let m = try? d.decode(MessageNew.self, from: payload) {
                lastMessage = m; messageTick += 1
                recentMessages.append(m); if recentMessages.count > 20 { recentMessages.removeFirst() }
                emit(.messageNew(m))
            }
        case "message.read": if let m = try? d.decode(MessageRead.self, from: payload) { emit(.messageRead(m)) }
        case "badge.update":
            if let b = try? d.decode(Badges.self, from: payload) { badge = b; badgeStore?.apply(b); emit(.badge(b)) }
        case "appointment.update": if let a = try? d.decode(AppointmentUpdate.self, from: payload) { emit(.appointment(a)) }
        case "notification.new":
            if let n = try? d.decode(AppNotification.self, from: payload) { notifications?.apply(n); emit(.notification(n)) }
        case "prescription.update": emit(.prescriptionUpdate)
        case "result.update": emit(.resultUpdate)
        case "refill.update": emit(.refillUpdate)
        case "task.update": emit(.taskUpdate)
        default: break   // referral_update and other doctor-only frames are not sent to patients; unknown types are ignored
        }
    }

    private func emit(_ e: RealtimeEvent) { for c in continuations.values { c.yield(e) } }

    #if DEBUG
    /// Debug only: hand the app an event as if the socket had pushed it. Used by the launch flags that prove a screen updates live.
    func inject(_ e: RealtimeEvent) { emit(e) }
    #endif
}
