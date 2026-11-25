import SwiftUI
import UserNotifications

@Observable @MainActor
final class TodayVM {
    var doses: [Dose] = []
    var next: Appointment?
    var error: String?
    var loading = false
    var busy: Set<String> = []

    func load() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            doses = try await APIClient.shared.get("/api/patients/me/doses", as: [Dose].self)
            let mine = try await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)
            next = mine.filter { $0.status == "booked" && $0.startsAt > Date() }.min { $0.startsAt < $1.startsAt }
            let current = doses
            Task { await Reminders.schedule(current) }  // never make the screen wait for a permission prompt
        } catch { self.error = error.localizedDescription }
    }

    func mark(_ d: Dose, _ status: String) async {
        busy.insert(d.id); defer { busy.remove(d.id) }
        do {
            try await APIClient.shared.fire("POST", "/api/patients/me/doses", body: ["medication_id": d.medicationId, "scheduled_at": JSON.iso(d.scheduledAt), "status": status])
            await load()
        } catch { self.error = error.localizedDescription }
    }
}

enum Reminders {
    static func schedule(_ doses: [Dose]) async {
        #if DEBUG
        if Launch.value("-noreminders") != nil { return }
        #endif
        let c = UNUserNotificationCenter.current()
        guard (try? await c.requestAuthorization(options: [.alert, .sound])) == true else { return }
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
}

struct TodayView: View {
    @Environment(Session.self) private var session
    @State private var vm = TodayVM()

    var body: some View {
        ScreenScroll {
            if let e = vm.error { ErrorBanner(message: e) { Task { await vm.load() } } }
            Card(title: "today.doses") {
                if vm.doses.isEmpty && !vm.loading { Text("today.no_doses").foregroundStyle(Color.muted) }
                ForEach(vm.doses) { d in
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name).font(.body.weight(.semibold))
                            Text("\(d.doseText) · \(d.scheduledAt.formatted(.dateTime.hour().minute().locale(L.locale)))").font(.subheadline).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        switch d.status {
                        case "taken": Badge(text: L.t("dose.taken"), tone: .ok)
                        case "skipped": Badge(text: L.t("dose.skipped"), tone: .neutral)
                        case "missed": Badge(text: L.t("dose.missed"), tone: .danger)
                        default: EmptyView()
                        }
                        if d.status == "pending" || d.status == "missed" {
                            Button { Task { await vm.mark(d, "taken") } } label: { Image(systemName: "checkmark.circle.fill").font(.title2) }
                                .accessibilityLabel(L.t("dose.mark_taken")).accessibilityIdentifier("take-\(d.name)").disabled(vm.busy.contains(d.id))
                            Button { Task { await vm.mark(d, "skipped") } } label: { Image(systemName: "xmark.circle").font(.title2).foregroundStyle(Color.muted) }
                                .accessibilityLabel(L.t("dose.mark_skipped")).disabled(vm.busy.contains(d.id))
                        }
                    }
                    .buttonStyle(.borderless)
                    if d.id != vm.doses.last?.id { Divider() }
                }
            }
            if let a = vm.next {
                Card(title: "today.next_appointment") {
                    Text(a.startsAt.formatted(.dateTime.weekday(.wide).day().month().hour().minute().locale(L.locale))).font(.body.weight(.semibold))
                    if let d = a.doctor { Text(d).foregroundStyle(Color.muted) }
                }
            }
            Text("app.disclaimer").font(.caption).foregroundStyle(Color.muted).multilineTextAlignment(.center)
        }
        .navigationTitle(session.user?.name.map { L.t("today.hello", $0) } ?? L.t("tab.today"))
        .task {
            await vm.load()
            #if DEBUG
            if let n = Launch.value("-take"), let d = vm.doses.first(where: { $0.name == n && ($0.status == "pending" || $0.status == "missed") }) { await vm.mark(d, "taken") }
            #endif
        }
        .refreshable { await vm.load() }
    }
}
