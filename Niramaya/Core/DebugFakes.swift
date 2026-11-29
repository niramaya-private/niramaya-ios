import Foundation

#if DEBUG
/// Debug only: an in memory conversation and a few notifications, so the live screens can be shown with no server.
/// `-fakeconvo 1` serves the conversation list and thread from memory. `-fakenotifs 1` serves notifications.
/// `-injectmsg <s>` delivers a doctor message after s seconds through the real event path (`RealtimeClient.inject`),
/// `-injectseen <s>` delivers a read receipt, `-injectnotif <s>` a notification. Nothing here compiles into Release.
@MainActor
enum DebugFakes {
    static var convo: Bool { Launch.has("-fakeconvo") }
    static var notifs: Bool { Launch.has("-fakenotifs") }
    static let doctorId = "fake-doctor"
    static let doctor = Counterpart(id: doctorId, name: "Dr. Asha Menon", role: "doctor")
    private static let t0 = Date().addingTimeInterval(-3 * 3600)

    static var messages: [ConversationMessage] = [
        ConversationMessage(id: "f1", sender: "doctor", body: "Good morning. How are your morning sugar readings this week?", createdAt: t0, readAt: t0),
        ConversationMessage(id: "f2", sender: "patient", body: "Mostly between 110 and 130. One 150 on Tuesday.", createdAt: t0.addingTimeInterval(900), readAt: nil),
    ]
    static var notifications: [AppNotification] = [
        AppNotification(id: "n1", kind: "appointment_confirmed", params: ["who": "Dr. Asha Menon", "starts_at": ISO8601DateFormatter().string(from: Date().addingTimeInterval(86400 * 2))], target: NotificationTarget(screen: "appointment", id: "a1"), createdAt: Date().addingTimeInterval(-1800), readAt: nil, unread: true),
        AppNotification(id: "n2", kind: "refill_decided", params: ["who": "Dr. Asha Menon", "medicine": "Metformin"], target: NotificationTarget(screen: "refill", id: "r1"), createdAt: Date().addingTimeInterval(-4 * 3600), readAt: nil, unread: true),
        AppNotification(id: "n3", kind: "task_assigned", params: ["who": "Dr. Asha Menon", "title": "Log blood pressure for two days"], target: NotificationTarget(screen: "task", id: "t1"), createdAt: Date().addingTimeInterval(-26 * 3600), readAt: Date(), unread: false),
        AppNotification(id: "n4", kind: "summary_released", params: [:], target: NotificationTarget(screen: "visit", id: "v1"), createdAt: Date().addingTimeInterval(-3 * 86400), readAt: Date(), unread: false),
    ]

    static var summaries: [ConversationSummary] {
        [ConversationSummary(threadId: doctorId, counterpart: doctor, lastMessage: messages.last, unread: messages.filter { $0.fromDoctor && $0.readAt == nil }.count),
         ConversationSummary(threadId: "fake-doctor-2", counterpart: Counterpart(id: "fake-doctor-2", name: "Dr. Venkatasubramanian Raghunathan", role: "doctor"), lastMessage: nil, unread: 0)]
    }

    static func deliverDoctorMessage(_ text: String, via rt: RealtimeClient) {
        let m = ConversationMessage(id: "f\(messages.count + 1)", sender: "doctor", body: text, createdAt: Date(), readAt: nil)
        messages.append(m)
        rt.inject(.messageNew(MessageNew(threadId: doctorId, messageId: m.id, sender: "doctor", preview: String(text.prefix(80)), createdAt: m.createdAt, unread: 1)))
    }

    static func deliverSeen(via rt: RealtimeClient) {
        let now = Date()
        messages = messages.map { var c = $0; if !c.fromDoctor && c.readAt == nil { c.readAt = now }; return c }
        rt.inject(.messageRead(MessageRead(threadId: doctorId, reader: "doctor", marked: 1, readAt: now)))
    }

    static func deliverNotification(via rt: RealtimeClient) {
        let n = AppNotification(id: "n\(notifications.count + 1)", kind: "appointment_rescheduled", params: ["who": "Dr. Asha Menon", "starts_at": ISO8601DateFormatter().string(from: Date().addingTimeInterval(86400 * 3))], target: NotificationTarget(screen: "appointment", id: "a1"), createdAt: Date(), readAt: nil, unread: true)
        rt.notifications?.apply(n); rt.inject(.notification(n))
    }

    /// Schedules the injections named by the launch flags. Called once when the tabs appear.
    static func schedule(_ rt: RealtimeClient) {
        if let s = Launch.value("-injectmsg").flatMap(Double.init) {
            Task { try? await Task.sleep(for: .seconds(s)); deliverDoctorMessage("Thank you. Please keep logging, and bring the readings on Monday. I have moved your visit to 10:30.", via: rt) }
        }
        if let s = Launch.value("-injectseen").flatMap(Double.init) { Task { try? await Task.sleep(for: .seconds(s)); deliverSeen(via: rt) } }
        if let s = Launch.value("-injectnotif").flatMap(Double.init) { Task { try? await Task.sleep(for: .seconds(s)); deliverNotification(via: rt) } }
    }
}
#endif
