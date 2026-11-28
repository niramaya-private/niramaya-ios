import SwiftUI

@Observable @MainActor
final class TodayVM {
    var appointments: [Appointment] = []
    var plan: [CareItem] = []
    var vitals: [VitalRow] = []
    var loading = false
    var vitalsLoaded = false

    func load(offline: Bool) async {
        guard !offline else { return }
        loading = true; defer { loading = false }
        appointments = ((try? await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)) ?? []).filter(\.isUpcoming).sorted { $0.startsAt < $1.startsAt }
        plan = (try? await APIClient.shared.get("/api/patients/me/care-plan", as: CarePlan.self))?.items ?? plan
        vitals = (try? await APIClient.shared.get("/api/patients/me/vitals?days=7&limit=1000", as: [VitalRow].self)) ?? vitals
        vitalsLoaded = true
    }

    /// The first open item of the signed care plan.
    var goal: CareItem? { plan.first { $0.status != "done" } }

    // Sums and latest values of what the API returned. Nothing is judged here.
    var stepsToday: Int? {
        let t = vitals.filter { $0.type == "steps" && Calendar.current.isDateInToday($0.measuredAt) }
        return t.isEmpty ? nil : Int(t.reduce(0) { $0 + $1.value }.rounded())
    }
    /// Today's steps, or the most recent day that has any (shown with its date), never a made up zero.
    var stepsLatest: (steps: Int, day: Date)? {
        let cal = Calendar.current
        guard let newest = vitals.filter({ $0.type == "steps" }).max(by: { $0.measuredAt < $1.measuredAt }) else { return nil }
        let day = vitals.filter { $0.type == "steps" && cal.isDate($0.measuredAt, inSameDayAs: newest.measuredAt) }
        return (Int(day.reduce(0) { $0 + $1.value }.rounded()), newest.measuredAt)
    }
    var heartRate: Int? { vitals.filter { $0.type == "heart_rate" }.max { $0.measuredAt < $1.measuredAt }.map { Int($0.value.rounded()) } }
    var sleepHours: Double? { vitals.filter { $0.type == "sleep_hours" }.max { $0.measuredAt < $1.measuredAt }?.value }
    /// Steps per day for the last seven days, oldest first. A day with no steps on file is nil (a gap), never zero.
    var stepsByDay: [Double?] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<7).reversed().map { back in
            guard let day = cal.date(byAdding: .day, value: -back, to: start) else { return nil }
            let rows = vitals.filter { $0.type == "steps" && cal.isDate($0.measuredAt, inSameDayAs: day) }
            return rows.isEmpty ? nil : rows.reduce(0) { $0 + $1.value }
        }
    }
}

private enum TodayRoute: Hashable { case health, connections, tasks }

/// Today answers one question: what do I do now. The next dose (or the next fixed thing), today's doses by time of day,
/// the week's health, what is connected, the latest message. Everything else lives in its own tab.
struct TodayView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages
    @Environment(ProfileStore.self) private var profiles
    @Environment(ToastCenter.self) private var toasts
    @Environment(TasksStore.self) private var tasks
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var vm = TodayVM()
    @State private var conns = ConnectionsStore()
    @State private var hc = HealthSyncCenter.shared
    @State private var route: TodayRoute?

    private var firstName: String { (profiles.profile?.name ?? session.user?.name ?? "").split(separator: " ").first.map(String.init) ?? "" }
    private var dateLine: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale)) }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            // The date and the first name, nothing else.
            KitPageTitle(verbatim: firstName.isEmpty ? dateLine : firstName, meta: firstName.isEmpty ? nil : dateLine)

            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? app.offlineSince ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await refresh() } } }
                if !app.flags.isEmpty { safetyBanner }
                hero
                if doses.waiting > 0 { Notice(verbatim: L.t("offline.waiting", doses.waiting)) }
            }

            tasksBlock
            quickActions
            medicinesBlock
            weekBlock
            connectionsBlock
            if let a = vm.appointments.first { appointmentBlock(a) }
            if let m = messages.items.first { messageBlock(m) }
            if let g = vm.goal { goalBlock(g) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $route) { r in
            switch r { case .health: HealthStatusView(); case .connections: ConnectionsView(); case .tasks: TasksView() }
        }
        .task {
            await refresh()
            await HealthSyncCenter.shared.syncOnOpen(app)
            await hc.loadStatus()
            await conns.load(offline: app.offline)
            if Launch.open == "reading" { route = .health }
            if Launch.open == "connections" { route = .connections }
            if let n = Launch.value("-take"), let d = doses.today.first(where: { $0.name == n && doses.status($0) != "taken" }) { doses.markTaken(d, toasts: toasts) }
        }
        .refreshable { await refresh(); await HealthSyncCenter.shared.syncOnOpen(app, force: true); await conns.load(offline: app.offline) }
    }

    private func refresh() async {
        await doses.load(offline: app.offline)
        await vm.load(offline: app.offline)
        await app.loadFlags()
        await messages.load(offline: app.offline)
        if !app.offline { await tasks.load() }
    }

    // MARK: follow-ups due

    /// Follow-up tasks that are late or due before the day ends. Nothing is shown when none is due.
    @ViewBuilder private var tasksBlock: some View {
        let due = tasks.dueNow
        if !due.isEmpty {
            Button { route = .tasks } label: {
                NirGroup(header: "task.due_now") {
                    ForEach(due.prefix(3)) { t in TaskRow(task: t) }
                    if due.count > 3 { ListRow(title: Text(verbatim: L.plural("task.more_count", due.count - 3)), leading: { EmptyView() }, trailing: { Chevron() }) }
                }
            }.buttonStyle(.plain).accessibilityHint(Text("task.open_hint")).accessibilityIdentifier("today-tasks")
        }
    }

    // MARK: safety

    private var safetyBanner: some View {
        Button { app.showSafetyNotice = true } label: {
            SeverityBanner(severity: .check, title: Text(L.t("today.doctor_needs", app.flags.count))) {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).padding(.top, 2).accessibilityHidden(true)
            }
        }
        .buttonStyle(.kitPress)
        .accessibilityHint(Text("today.doctor_needs.hint"))
        .accessibilityIdentifier("safety-banner")
    }

    // MARK: next up

    @ViewBuilder private var hero: some View {
        if !doses.loaded {
            NirCard { VStack(alignment: .leading, spacing: 12) { Skeleton(width: 90, height: 12); Skeleton(width: 220, height: 24); Skeleton(height: 48) } }
        } else if let d = doses.next {
            doseHero(d)
        } else if let a = vm.appointments.first {
            appointmentHero(a)
        } else if doses.allTaken {
            NirCard {
                AdaptiveStack(spacing: 16) {
                    NirFigure(value: "\(doses.takenCount)/\(doses.today.count)", caption: "today.all_done", scale: .large)
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(NirColor.accent).accessibilityHidden(true)
                }
            }
        }
    }

    private func heroLabel(_ icon: String, time: String) -> some View {
        AdaptiveStack(spacing: 4, alignment: .firstTextBaseline) {
            Label { Text("home.next_up").font(.ui(13, .uiStrong, relativeTo: .footnote)) } icon: { Image(systemName: icon).font(.system(size: 12, weight: .regular)) }
                .foregroundStyle(NirColor.dim2)
            Spacer(minLength: 8)
            Text(verbatim: time).font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func doseHero(_ d: Dose) -> some View {
        let due = doses.due(d)
        let missed = doses.status(d) == "missed"
        return NirCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                heroLabel("pills", time: Fmt.time(due))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: d.name).font(.display(28, relativeTo: .title)).tracking(-0.3).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: d.doseText).font(.ui(17, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: missed ? L.t("today.missed_figure") : relative(due)).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                }
                AdaptiveStack(spacing: 10) {
                    Button { withAnimation(reduce ? nil : .smooth(duration: 0.2)) { doses.markTaken(d, toasts: toasts) } } label: {
                        Label("home.take_now", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("take-\(d.name)")
                    .disabled(due.timeIntervalSinceNow > 2 * 3600)
                    if missed {
                        Button { Task { await doses.markSkipped(d) } } label: { Text("today.skip").frame(maxWidth: .infinity) }.buttonStyle(.kit(.secondary, fullWidth: true))
                    } else {
                        Button { doses.snooze(d, toasts: toasts) } label: { Text("today.snooze").frame(maxWidth: .infinity) }.buttonStyle(.kit(.secondary, fullWidth: true))
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L.t("today.hero.a11y", d.name, d.doseText, relative(due))))
    }

    private func appointmentHero(_ a: Appointment) -> some View {
        NirCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                heroLabel("calendar", time: Fmt.time(a.startsAt))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: a.doctor ?? L.t("appt.title")).font(.display(28, relativeTo: .title)).tracking(-0.3).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)).font(.ui(17, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.dim2)
                    if a.isCheckedIn { CheckedInTag().padding(.top, 2) }
                }
                Button { openCare(.appointments) } label: { Text("home.view_details").frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true))
            }
        }
    }

    private func relative(_ due: Date) -> String {
        let m = Int((due.timeIntervalSinceNow / 60).rounded(.up))
        if m <= 0 { return L.t("today.now") }
        if m < 60 { return L.t("today.in_min", m) }
        return L.t("today.in_hours", m / 60, m % 60)
    }

    private func openCare(_ s: CareSegment) { app.care = s; app.tab = 2 }

    // MARK: quick actions

    private var quickActions: some View {
        ActionRow(items: [
            .init(icon: "sparkles", title: "home.qa.ask", identifier: "ask-card") { app.showAsk = true },
            .init(icon: "qrcode", title: "home.qa.qr", identifier: "qa-qr") { app.showShare = true },
            .init(icon: "envelope", title: "home.qa.messages", badge: messages.unread, identifier: "qa-messages") { app.showMessages() },
            .init(icon: "waveform.path.ecg", title: "home.qa.reading", identifier: "qa-reading") { route = .health },
        ])
    }

    // MARK: today's medicines

    private var overdueCount: Int { doses.today.filter { doses.status($0) == "missed" }.count }

    private func mark(_ d: Dose) -> DoseMark {
        switch doses.status(d) { case "taken": .taken; case "missed": .overdue; case "skipped": .skipped; default: .pending }
    }

    @ViewBuilder private var medicinesBlock: some View {
        HomeSection(header: SectionHeader("today.meds", action: "home.see_all", perform: { app.tab = 1 })) {
            if !doses.loaded {
                SkeletonList()
            } else if doses.today.isEmpty {
                NirGroup { EmptyState("today.empty").padding(.vertical, 8) }
            } else {
                HStack(spacing: 14) {
                    ProgressRing(progress: Double(doses.takenCount) / Double(max(1, doses.today.count)), size: 52, lineWidth: 6) {
                        Text(verbatim: "\(doses.takenCount)/\(doses.today.count)").font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.ink).minimumScaleFactor(0.6).lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("today.meds.count", doses.takenCount, doses.today.count)).font(.ui(16, .uiStrong, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                        // One line for all of them, instead of one chip on every row.
                        if overdueCount > 0 { Text(L.t("today.not_taken", overdueCount)).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                ForEach(DayPart.allCases) { part in
                    let rows = doses.today.filter { DayPart.of($0.scheduledAt) == part }
                    if !rows.isEmpty {
                        NirGroup(header: part.key) {
                            ForEach(rows) { d in
                                TimelineRow(mark: mark(d), title: "\(d.name) \(d.doseText)", time: Fmt.time(d.scheduledAt), onToggle: {
                                    withAnimation(reduce ? nil : .smooth(duration: 0.2)) { doses.markTaken(d, toasts: toasts) }
                                })
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: health this week

    private var healthStatus: ConnectionStatus { conns.healthStatus(local: app.lastHealthSync, hasSamples: !hc.lastSample.isEmpty) }

    private var weekBlock: some View {
        let none = vm.vitalsLoaded && vm.stepsLatest == nil && vm.heartRate == nil && vm.sleepHours == nil
        return HomeSection(header: SectionHeader("home.week")) {
            if !vm.vitalsLoaded && !app.offline {
                NirGroup { Skeleton(height: 56).padding(.vertical, 14) }
            } else if none {
                Button { route = .health } label: { NirGroup { ListRow(icon: "heart.text.square", title: Text("home.connect")) } }.buttonStyle(.plain).accessibilityIdentifier("connect-health")
            } else {
                NirGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        NirFigure(value: vm.stepsLatest.map { $0.steps.formatted(.number.locale(L.locale)) }, unit: nil,
                                  caption: LocalizedStringKey(L.t("home.steps") + ", " + (vm.stepsLatest.map { Calendar.current.isDateInToday($0.day) ? L.t("home.steps.unit") : Fmt.dayMonth($0.day) } ?? L.t("home.steps.unit"))), scale: .large)
                        NirTrend(points: vm.stepsByDay)
                    }
                    .padding(.vertical, 14)
                    AdaptiveStack(spacing: 24, alignment: .top) {
                        NirFigure(value: vm.heartRate.map { $0.formatted(.number.locale(L.locale)) }, unit: "home.hr.unit", caption: "home.hr", scale: .row)
                        NirFigure(value: vm.sleepHours.map { $0.formatted(.number.precision(.fractionLength(1)).locale(L.locale)) }, unit: "home.sleep.unit", caption: "home.sleep", scale: .row)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 14)
                }
            }
        }
    }

    // MARK: connections

    @ViewBuilder private var connectionsBlock: some View {
        if conns.loaded {
            NirGroup { ConnectionsSummaryRow(store: conns, healthStatus: healthStatus) { route = .connections } }
        }
    }

    // MARK: appointment, message, goal

    private func appointmentBlock(_ a: Appointment) -> some View {
        HomeSection(header: SectionHeader("today.next_appt", action: "home.see_all", perform: { openCare(.appointments) })) {
            Button { openCare(.appointments) } label: {
                NirGroup {
                    ListRow(title: Text(verbatim: a.doctor ?? L.t("appt.title")), subtitle: Text(verbatim: "\(Fmt.weekdayDayMonth(a.startsAt)), \(Fmt.time(a.startsAt))"),
                            leading: { IconDisc(symbol: "calendar") }, trailing: { if a.isCheckedIn { CheckedInTag() }; Chevron() })
                }
            }.buttonStyle(.plain)
        }
    }

    private func messageBlock(_ m: DoctorMessage) -> some View {
        HomeSection(header: SectionHeader("home.message", action: "home.see_all", perform: { app.showMessages() })) {
            Button { app.showMessages() } label: {
                NirGroup {
                    ListRow(title: Text(verbatim: DoctorMessage.plain(m.title) ?? ""), subtitle: Text(verbatim: m.previewText), unread: m.isUnread,
                            leading: { IconDisc(symbol: m.kindIcon) }, trailing: { Chevron() })
                }
            }.buttonStyle(.plain).accessibilityIdentifier("messages-banner")
        }
    }

    private func goalBlock(_ g: CareItem) -> some View {
        HomeSection(header: SectionHeader("home.goal")) {
            NirGroup {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: g.text).font(.ui(17, .uiMedium, relativeTo: .headline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    Button { Task { try? await APIClient.shared.fire("PATCH", "/api/care-items/\(g.id)", body: ["status": "done"]); Haptic.success(); await vm.load(offline: app.offline) } } label: {
                        Label("home.goal.done", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }.buttonStyle(.kit(.secondary, fullWidth: true))
                }
                .padding(.vertical, 14)
            }
        }
    }
}
