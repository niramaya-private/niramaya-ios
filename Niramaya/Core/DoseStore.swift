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

    /// A load that is already running is joined, not repeated: the app starts one at sign in, and Today asks again a moment later.
    private var loading: Task<Void, Never>?

    func load(offline: Bool) async {
        if let t = loading { await t.value; return }
        let t = Task { await self.loadNow(offline: offline) }
        loading = t
        await t.value
        loading = nil
    }

    private func loadNow(offline: Bool) async {
        error = nil
        #if DEBUG
        if let n = Launch.value("-fakedoses").flatMap(Int.init) { if !loaded { loadFake(n) }; loaded = true; return }
        #endif
        if offline { restoreCache(); loaded = true; return }
        // Today and the medicines are independent: ask for both at once.
        async let medsReq = try? await APIClient.shared.get("/api/patients/me/medications", as: [Medication].self)
        do {
            today = try await APIClient.shared.get("/api/patients/me/doses", as: [Dose].self)
            cache(today)
            meds = (await medsReq) ?? meds
            let current = today
            Task { await Reminders.schedule(current) }
            // The earlier days are only for a medicine's seven day bars: fetched when one is opened, then kept fresh here.
            week = weekLoaded ? await fetchWeek() + [DayDoses(day: Date(), doses: today)] : [DayDoses(day: Date(), doses: today)]
        } catch let e as APIError where e.code == "NETWORK_ERROR" { restoreCache() }
        catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
        loaded = true
    }

    #if DEBUG
    /// `-fakedoses N`: N made up doses spread over today (every other one already due), nothing goes to the server.
    private func loadFake(_ n: Int) {
        let start = Calendar.current.startOfDay(for: Date())
        let names = ["Metformin", "Amlodipine", "Vitamin D3", "Atorvastatin", "Aspirin", "Pantoprazole", "Losartan", "Calcium", "Iron", "Omega 3", "Levothyroxine", "Folic acid"]
        today = (0..<n).map { i in
            let at = i % 2 == 0 ? Date().addingTimeInterval(Double(-10 + i) * 60) : start.addingTimeInterval(Double(8 + i * 2) * 3600)
            return Dose(medicationId: "fake-\(i)", name: names[i % names.count], doseText: "\(250 + i * 10) mg", scheduledAt: at, status: "pending")
        }
        meds = []
        week = [DayDoses(day: Date(), doses: today)]
    }
    #endif

    /// The six days before today, oldest first, fetched together.
    private var weekLoaded = false

    /// Called by the medicine sheet. The first call fetches the six earlier days (together); later loads keep them current.
    func ensureWeek() async {
        guard !weekLoaded else { return }
        weekLoaded = true
        week = await fetchWeek() + [DayDoses(day: Date(), doses: today)]
    }

    private func fetchWeek() async -> [DayDoses] {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Config.tz
        let days: [(Date, String)] = stride(from: 6, through: 1, by: -1).compactMap { back in
            guard let d = cal.date(byAdding: .day, value: -back, to: Date()) else { return nil }
            let c = cal.dateComponents([.year, .month, .day], from: d)
            return (d, String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
        }
        return await withTaskGroup(of: (Int, DayDoses).self) { group in
            for (i, day) in days.enumerated() {
                group.addTask { (i, DayDoses(day: day.0, doses: (try? await APIClient.shared.get("/api/patients/me/doses?date=\(day.1)", as: [Dose].self)) ?? [])) }
            }
            var out: [(Int, DayDoses)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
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

    /// Doses waiting out their 5 second Undo window, each with its own timer so any number can be ticked, in any order.
    private var pendingSends: [String: Task<Void, Never>] = [:]
    /// A debug-only delay for every server call (`-slowapi <ms>`), to watch optimistic state under a slow API.
    private func slowDown() async {
        #if DEBUG
        if let ms = Launch.value("-slowapi").flatMap(Int.init) { try? await Task.sleep(for: .milliseconds(ms)) }
        #endif
    }
    private var fake: Bool { Launch.value("-fakedoses") != nil }

    /// Shows taken now, tells the server in 5 seconds unless Undo is tapped. Safe to call again for the same dose (it is ignored).
    func markTaken(_ d: Dose, toasts: ToastCenter) { Haptic.success(); defer5(d, "taken", toasts: toasts, text: L.t("dose.toast_taken", d.name)) }

    /// Skipping works the same way: shown at once, sent after 5 seconds, Undo in between.
    func markSkipped(_ d: Dose, toasts: ToastCenter? = nil) async {
        guard isOpen(d), pendingSends[d.id] == nil else { return }
        Haptic.light()
        if let toasts { defer5(d, "skipped", toasts: toasts, text: L.t("dose.toast_skipped", d.name)) }
        else { withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .smooth(duration: 0.3)) { optimistic[d.id] = "skipped" }; await send(d, "skipped", toasts: nil) }
    }

    private func defer5(_ d: Dose, _ status: String, toasts: ToastCenter, text: String) {
        guard isOpen(d), pendingSends[d.id] == nil else { return }
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .smooth(duration: 0.3)) { optimistic[d.id] = status }
        // Written to disk at once: if the app is closed inside the 5 second Undo window, the next launch still sends it.
        enqueue(PendingDose(medicationId: d.medicationId, scheduledAt: JSON.iso(d.scheduledAt), status: status))
        pendingSends[d.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            self.pendingSends[d.id] = nil
            await self.send(d, status, toasts: toasts)
        }
        toasts.undoable(text) { [weak self] in self?.undoTaken(d, status) }
    }

    func isOpen(_ d: Dose) -> Bool { let s = status(d); return s == "pending" || s == "missed" }

    private func undoTaken(_ d: Dose, _ status: String = "taken") {
        pendingSends[d.id]?.cancel(); pendingSends[d.id] = nil
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .smooth(duration: 0.3)) { optimistic[d.id] = nil }
        dequeue(PendingDose(medicationId: d.medicationId, scheduledAt: JSON.iso(d.scheduledAt), status: status))
    }

    /// The app is going to the background: send everything still waiting out its Undo window now.
    func flushPending(toasts: ToastCenter) {
        let waiting = today.filter { pendingSends[$0.id] != nil }
        for d in waiting { pendingSends[d.id]?.cancel(); pendingSends[d.id] = nil; let st = optimistic[d.id] ?? "taken"; Task { await send(d, st, toasts: toasts) } }
    }

    private func send(_ d: Dose, _ status: String, toasts: ToastCenter?) async {
        let p = PendingDose(medicationId: d.medicationId, scheduledAt: JSON.iso(d.scheduledAt), status: status)
        if fake { await slowDown(); dequeue(p); return }   // debug: keep the local state, nothing goes to the server
        do {
            await slowDown()
            try await APIClient.shared.fire("POST", "/api/patients/me/doses", body: ["medication_id": d.medicationId, "scheduled_at": JSON.iso(d.scheduledAt), "status": status])
            dequeue(p)
            // Reload first, then drop the local state, so the row never flashes back to pending between the two.
            if let fresh = try? await APIClient.shared.get("/api/patients/me/doses", as: [Dose].self) {
                today = fresh; cache(fresh)
                if let i = week.indices.last { week[i] = DayDoses(day: week[i].day, doses: fresh) }
            }
            optimistic[d.id] = nil
        } catch let e as APIError where e.code == "NETWORK_ERROR" {
            enqueue(p)   // stays shown as done, goes out when the network is back
        } catch {
            // The server said no: roll back, and say so.
            dequeue(p); optimistic[d.id] = nil
            Haptic.warning()
            toasts?.say(L.t("dose.toast_failed", d.name))
        }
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
    /// Waiting for the network: not the doses still inside their 5 second Undo window.
    var waiting: Int { max(0, queue.count - pendingSends.count) }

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
