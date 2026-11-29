import SwiftUI
import UserNotifications

struct DayDoses: Identifiable { let day: Date; let doses: [Dose]; var id: Date { day } }

/// Today's doses and the last week, shared by Today and Medicines. Marking a dose is optimistic and the server call waits 5 seconds so Undo is real.
@Observable @MainActor
final class DoseStore {
    var today: [Dose] = []
    var week: [DayDoses] = []
    var meds: [Medication] = []
    var error: String?
    var loaded = false
    /// dose id to local state shown before the server hears about it
    var optimistic: [String: String] = [:]
    var snoozeMinutes: [String: Int] = [:]

    func load(offline: Bool) async {
        error = nil
        if offline { restoreCache(); loaded = true; return }
        do {
            today = try await APIClient.shared.get("/api/patients/me/doses", as: [Dose].self)
            cache(today)
            meds = (try? await APIClient.shared.get("/api/patients/me/medications", as: [Medication].self)) ?? meds
            let current = today
            Task { await Reminders.schedule(current) }
            await loadWeek()
        } catch let e as APIError where e.code == "NETWORK_ERROR" { restoreCache() }
        catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
        loaded = true
    }

    private func loadWeek() async {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Config.tz
        var out: [DayDoses] = []
        for back in stride(from: 6, through: 1, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -back, to: Date()) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: d)
            let ds = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
            let doses = (try? await APIClient.shared.get("/api/patients/me/doses?date=\(ds)", as: [Dose].self)) ?? []
            out.append(DayDoses(day: d, doses: doses))
        }
        out.append(DayDoses(day: Date(), doses: today))
        week = out
    }

    func status(_ d: Dose) -> String {
        #if DEBUG
        // `-fakemissed 1`: a pending dose whose time has passed counts as missed, so the Missed earlier group can be shown at any hour.
        if Launch.has("-fakemissed"), optimistic[d.id] == nil, d.status == "pending", due(d) < Date() { return "missed" }
        #endif
        return optimistic[d.id] ?? d.status
    }

    var next: Dose? {
        let open = today.filter { status($0) == "pending" || status($0) == "missed" }
        return open.first { status($0) == "pending" } ?? open.first
    }
    var allTaken: Bool { !today.isEmpty && today.allSatisfy { status($0) == "taken" || status($0) == "skipped" } }
    var takenCount: Int { today.filter { status($0) == "taken" }.count }

    func due(_ d: Dose) -> Date { d.scheduledAt.addingTimeInterval(Double(snoozeMinutes[d.id] ?? 0) * 60) }

    /// Shows taken now, tells the server in 5 seconds unless Undo is tapped.
    func markTaken(_ d: Dose, toasts: ToastCenter) {
        Haptic.success()
        optimistic[d.id] = "taken"
        // Written to disk at once: if the app is closed inside the 5 second Undo window, the next launch still sends it.
        let pending = PendingDose(medicationId: d.medicationId, scheduledAt: JSON.iso(d.scheduledAt), status: "taken")
        enqueue(pending)
        toasts.deferred(L.t("dose.toast_taken", d.name), undo: { [weak self] in self?.optimistic[d.id] = nil; self?.dequeue(pending) }) { [weak self] in
            Task { @MainActor in await self?.send(d, "taken") }
        }
    }

    func markSkipped(_ d: Dose) async { Haptic.light(); optimistic[d.id] = "skipped"; await send(d, "skipped") }

    private func send(_ d: Dose, _ status: String) async {
        do {
            try await APIClient.shared.fire("POST", "/api/patients/me/doses", body: ["medication_id": d.medicationId, "scheduled_at": JSON.iso(d.scheduledAt), "status": status])
            dequeue(PendingDose(medicationId: d.medicationId, scheduledAt: JSON.iso(d.scheduledAt), status: status))
            optimistic[d.id] = nil
            today = (try? await APIClient.shared.get("/api/patients/me/doses", as: [Dose].self)) ?? today
            cache(today)
            if let i = week.indices.last { week[i] = DayDoses(day: week[i].day, doses: today) }
        } catch let e as APIError where e.code == "NETWORK_ERROR" {
            enqueue(PendingDose(medicationId: d.medicationId, scheduledAt: JSON.iso(d.scheduledAt), status: status))
        } catch { dequeue(PendingDose(medicationId: d.medicationId, scheduledAt: JSON.iso(d.scheduledAt), status: status)); optimistic[d.id] = nil; self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    func snooze(_ d: Dose, toasts: ToastCenter) {
        Haptic.light()
        snoozeMinutes[d.id, default: 0] += 10
        toasts.say(L.t("dose.toast_snoozed"))
        Task {
            let c = UNMutableNotificationContent(); c.title = L.t("reminder.title"); c.body = L.t("reminder.body", d.name, d.doseText); c.sound = .default
            let req = UNNotificationRequest(identifier: d.id + "-snooze", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false))
            try? await UNUserNotificationCenter.current().add(req)
        }
    }

    // MARK: offline support: last doses are kept, actions wait in a queue and go out when the network is back

    struct PendingDose: Codable { let medicationId: String; let scheduledAt: String; let status: String }
    var queue: [PendingDose] = (try? JSONDecoder().decode([PendingDose].self, from: UserDefaults.standard.data(forKey: "doseQueue") ?? Data())) ?? []
    var cachedAt: Date? = UserDefaults.standard.object(forKey: "dosesCachedAt") as? Date
    var waiting: Int { queue.count }

    private func enqueue(_ p: PendingDose) {
        if !queue.contains(where: { $0.medicationId == p.medicationId && $0.scheduledAt == p.scheduledAt }) { queue.append(p); savePending() }
    }
    private func dequeue(_ p: PendingDose) {
        queue.removeAll { $0.medicationId == p.medicationId && $0.scheduledAt == p.scheduledAt }; savePending()
    }

    private func savePending() { UserDefaults.standard.set(try? JSONEncoder().encode(queue), forKey: "doseQueue") }

    func flushQueue() async {
        guard !queue.isEmpty else { return }
        var rest: [PendingDose] = []
        for p in queue {
            do { try await APIClient.shared.fire("POST", "/api/patients/me/doses", body: ["medication_id": p.medicationId, "scheduled_at": p.scheduledAt, "status": p.status]) }
            catch let e as APIError where e.code == "NETWORK_ERROR" { rest.append(p) }
            catch {}
        }
        queue = rest; savePending()
    }

    private struct CachedDose: Codable { let medicationId: String; let name: String; let doseText: String; let scheduledAt: Date; let status: String }
    private func cache(_ d: [Dose]) {
        let c = d.map { CachedDose(medicationId: $0.medicationId, name: $0.name, doseText: $0.doseText, scheduledAt: $0.scheduledAt, status: $0.status) }
        UserDefaults.standard.set(try? JSONEncoder().encode(c), forKey: "dosesCache")
        let now = Date(); UserDefaults.standard.set(now, forKey: "dosesCachedAt"); cachedAt = now
    }
    private func restoreCache() {
        guard let data = UserDefaults.standard.data(forKey: "dosesCache"), let c = try? JSONDecoder().decode([CachedDose].self, from: data) else { return }
        today = c.map { Dose(medicationId: $0.medicationId, name: $0.name, doseText: $0.doseText, scheduledAt: $0.scheduledAt, status: $0.status) }
    }
}

enum Reminders {
    static func schedule(_ doses: [Dose]) async {
        if Launch.has("-noreminders") || !UserDefaults.standard.bool(forKey: "remindersOn") && UserDefaults.standard.object(forKey: "remindersOn") != nil { return }
        let c = UNUserNotificationCenter.current()
        let settings = await c.notificationSettings()
        if settings.authorizationStatus == .notDetermined { return }  // asked once, in first run, never from a background load
        guard settings.authorizationStatus == .authorized else { return }
        c.removeAllPendingNotificationRequests()
        for d in doses where d.status == "pending" && d.scheduledAt > Date() {
            let content = UNMutableNotificationContent()
            content.title = L.t("reminder.title")
            content.body = L.t("reminder.body", d.name, d.doseText)
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d.scheduledAt)
            try? await c.add(UNNotificationRequest(identifier: d.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    static func ask() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }
}
