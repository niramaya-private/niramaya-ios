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
    /// One number per day for the last seven days, oldest first. A day with nothing on file is nil (a gap), never zero.
    func daily(_ type: String, _ agg: ([Double]) -> Double) -> [Double?] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        return (0..<7).reversed().map { back in
            guard let day = cal.date(byAdding: .day, value: -back, to: start) else { return nil }
            let rows = vitals.filter { $0.type == type && cal.isDate($0.measuredAt, inSameDayAs: day) }.map(\.value)
            return rows.isEmpty ? nil : agg(rows)
        }
    }
    var heartDaily: [Double?] { daily("heart_rate") { $0.reduce(0, +) / Double($0.count) } }
    var sleepDaily: [Double?] { daily("sleep_hours") { $0.reduce(0, +) } }
    var systolicDaily: [Double?] { daily("blood_pressure") { $0.reduce(0, +) / Double($0.count) } }
    /// The newest blood pressure reading as the API stored it (systolic over diastolic). Nothing is judged here.
    var bpLatest: (sys: Int, dia: Int?)? {
        vitals.filter { $0.type == "blood_pressure" }.max { $0.measuredAt < $1.measuredAt }.map { (Int($0.value.rounded()), $0.value2.map { Int($0.rounded()) }) }
    }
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
    @Environment(ThreadsStore.self) private var threads
    @Environment(ProfileStore.self) private var profiles
    @Environment(ToastCenter.self) private var toasts
    @Environment(TasksStore.self) private var tasks
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var size
    @State private var vm = TodayVM()
    @State private var conns = ConnectionsStore()
    @State private var hc = HealthSyncCenter.shared
    @State private var route: TodayRoute?
    @State private var doseSheet: Dose?
    @State private var showNotifs = false
    @State private var refreshTick = 0
    @Environment(NotificationsStore.self) private var notifications
    @Environment(BadgeStore.self) private var badges
    @ScaledMetric(relativeTo: .title) private var ringSize: CGFloat = 92

    private var firstName: String { (profiles.profile?.name ?? session.user?.name ?? "").split(separator: " ").first.map(String.init) ?? "" }
    private var dateLine: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale)) }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            header

            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? app.offlineSince ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await refresh() } } }
                if !app.flags.isEmpty { safetyBanner }
                hero
                if doses.waiting > 0 { Notice(verbatim: L.t("offline.waiting", doses.waiting)) }
            }

            TrendsCard(reload: refreshTick)
            quickActions
            tasksBlock
            medicinesBlock
            weekBlock
            connectionsBlock
            if let a = vm.appointments.first { appointmentBlock(a) }
            if let t = threads.threads.first(where: { $0.lastMessage != nil }) { conversationBlock(t) }
            if let g = vm.goal { goalBlock(g) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $route) { r in
            switch r { case .health: HealthStatusView(); case .connections: ConnectionsView(); case .tasks: TasksView() }
        }
        .nirSheet(item: $doseSheet) { d in DoseSheet(dose: d) }
        .nirSheet(isPresented: $showNotifs, detents: [.medium, .large]) { NotificationsSheet() }
        .task {
            await refresh()
            await HealthSyncCenter.shared.syncOnOpen(app)
            await hc.loadStatus()
            await conns.load(offline: app.offline)
            if !app.offline { await notifications.load() }
            if Launch.open == "notifications" { showNotifs = true }
            if Launch.open == "reading" { route = .health }
            if Launch.open == "connections" { route = .connections }
            if Launch.open == "dosesheet", let d = doses.next ?? doses.today.first { doseSheet = d }
            if let n = Launch.value("-take"), let d = doses.today.first(where: { $0.name == n && doses.status($0) != "taken" }) { doses.markTaken(d, toasts: toasts) }
        }
        .onRealtime { e in switch e { case .appointment, .notification, .resync: await vm.load(offline: app.offline); await notifications.load(); await tasks.load(); default: break } }
        .refreshable { await refresh(); await HealthSyncCenter.shared.syncOnOpen(app, force: true); await conns.load(offline: app.offline) }
    }

    // MARK: header

    /// The date, then a greeting by the hour. No tagline.
    private var header: some View {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "morning" : (h < 17 ? "afternoon" : "evening")
        let unread = max(notifications.unread, badges.value.notificationsUnread)
        let msgs = max(badges.value.messagesUnread, threads.unreadTotal)
        return VStack(alignment: .leading, spacing: 18) {
            // The top bar: me on the left, messages and notifications on the right, each with a dot when something is new.
            HStack(spacing: 10) {
                Button { Haptic.selection(); app.tab = 4 } label: {
                    AvatarView(seed: profiles.profile?.avatarSeed, name: profiles.profile?.name ?? session.user?.name ?? "", size: 44).frame(width: 44, height: 44)
                }
                .buttonStyle(.kitPress).accessibilityLabel(Text("tab.more")).accessibilityIdentifier("top-profile")
                Spacer(minLength: 0)
                topButton("envelope", label: "tab.messages", dot: msgs > 0, id: "top-messages") { app.showMessages() }
                topButton("bell", label: "notif.title", dot: unread > 0, id: "bell") { showNotifs = true }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: dateLine.uppercased()).font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.8).foregroundStyle(NirColor.dim)
                Text(verbatim: firstName.isEmpty ? L.t("today.greet.\(part).noname") : L.t("today.greet.\(part)", firstName))
                    .font(.display(34, relativeTo: .largeTitle)).tracking(-0.5).foregroundStyle(NirColor.ink)
                    .lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func topButton(_ symbol: String, label: LocalizedStringKey, dot: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button { Haptic.selection(); action() } label: {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(NirColor.ink)
                .frame(width: 44, height: 44).nirLayered(radius: 22)
                .overlay(alignment: .topTrailing) { if dot { Circle().fill(NirColor.accent).frame(width: 11, height: 11).overlay(Circle().strokeBorder(NirColor.background, lineWidth: 2)).offset(x: -3, y: 3).accessibilityHidden(true) } }
        }
        .buttonStyle(.kitPress).accessibilityLabel(Text(label)).accessibilityValue(dot ? Text("state.new") : Text(verbatim: "")).accessibilityIdentifier(id)
    }

    private func refresh() async {
        refreshTick += 1
        await doses.load(offline: app.offline)
        await vm.load(offline: app.offline)
        await app.loadFlags()
        await threads.load()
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

    /// The hero: deep pine, the next thing to do on the left as a countdown ring, and three honest figures under it.
    @ViewBuilder private var hero: some View {
        if !doses.loaded {
            NirSkeletonCard(height: 300)
        } else {
            NirHero {
                VStack(alignment: .leading, spacing: 18) {
                    if let d = doses.next { doseTop(d) }
                    else if let a = vm.appointments.first { appointmentTop(a) }
                    else { quietTop }
                    Rectangle().fill(NirColor.stageDim.opacity(0.22)).frame(height: 1)
                    heroStats
                }
            }
        }
    }

    private func eyebrow(_ icon: String, _ key: LocalizedStringKey) -> some View {
        Label { Text(key).font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.6).textCase(.uppercase) } icon: { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
            .foregroundStyle(NirColor.stageDim)
    }

    /// Minutes until a dose, as the ring's centre. Pure presentation of a clock difference, no judgement.
    private func ringCentre(_ due: Date, missed: Bool) -> (big: String, small: String) {
        if missed { return (L.t("today.missed_figure"), "") }
        let m = Int((due.timeIntervalSinceNow / 60).rounded(.up))
        if m <= 0 { return (L.t("today.now"), "") }
        if m < 60 { return ("\(m)", L.t("today.unit_min")) }
        return ("\(m / 60)", L.t("today.unit_h"))
    }

    private func doseTop(_ d: Dose) -> some View {
        let due = doses.due(d)
        let missed = doses.status(d) == "missed"
        let mins = max(0, due.timeIntervalSinceNow / 60)
        let centre = ringCentre(due, missed: missed)
        return VStack(alignment: .leading, spacing: 16) {
            Button { Haptic.selection(); doseSheet = d } label: {
                AdaptiveStack(spacing: 18) {
                    NirRing(progress: missed ? 0 : 1 - min(mins, 240) / 240, size: min(ringSize, 150), lineWidth: 10, track: NirColor.stageWash, tint: NirColor.glow.opacity(0.6), lit: NirColor.glow) {
                        VStack(spacing: 0) {
                            Text(verbatim: centre.big).font(.nir(.mono, size: missed ? 14 : 24, relativeTo: .title2)).minimumScaleFactor(0.6).lineLimit(1)
                            if !centre.small.isEmpty { Text(verbatim: centre.small).font(.ui(11, .uiMedium, relativeTo: .caption2)).foregroundStyle(NirColor.stageDim).lineLimit(1) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        eyebrow("pills", "home.next_up")
                        Text(verbatim: d.name).font(.display(26, relativeTo: .title2)).tracking(-0.3).lineLimit(2).minimumScaleFactor(0.8)
                        Text(verbatim: d.doseText).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.stageDim).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: Fmt.time(due)).font(.nir(.mono, size: 14, relativeTo: .footnote)).foregroundStyle(NirColor.stageDim)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(L.t("today.hero.a11y", d.name, d.doseText, missed ? L.t("today.missed_figure") : relative(due))))
            .accessibilityHint(Text("dose.sheet.open_hint"))
            AdaptiveStack(spacing: 10) {
                Button { withAnimation(reduce ? nil : .smooth(duration: 0.2)) { doses.markTaken(d, toasts: toasts) } } label: {
                    Label("home.take_now", systemImage: "checkmark").frame(maxWidth: .infinity)
                }
                .buttonStyle(HeroButton(primary: true)).accessibilityIdentifier("take-\(d.name)")
                .disabled(due.timeIntervalSinceNow > 2 * 3600)
                if missed {
                    Button { Task { await doses.markSkipped(d) } } label: { Text("today.skip").frame(maxWidth: .infinity) }.buttonStyle(HeroButton(primary: false))
                } else {
                    Button { doses.snooze(d, toasts: toasts) } label: { Text("today.snooze").frame(maxWidth: .infinity) }.buttonStyle(HeroButton(primary: false))
                }
            }
        }
    }

    private func appointmentTop(_ a: Appointment) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                eyebrow("calendar", "today.next_appt")
                Text(verbatim: a.doctor ?? L.t("appt.title")).font(.display(26, relativeTo: .title2)).tracking(-0.3).fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\(Fmt.weekdayDayMonth(a.startsAt)), \(Fmt.time(a.startsAt))").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.stageDim)
                if a.isCheckedIn { CheckedInTag().foregroundStyle(NirColor.glow).padding(.top, 2) }
            }
            Button { openCare(.appointments) } label: { Text("home.view_details").frame(maxWidth: .infinity) }.buttonStyle(HeroButton(primary: true))
        }
    }

    private var quietTop: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)).foregroundStyle(NirColor.stage)
                .frame(width: 56, height: 56).background(NirColor.glow, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(doses.today.isEmpty ? "today.empty" : "today.all_done").font(.display(22, relativeTo: .title3))
            }
            Spacer(minLength: 0)
        }
    }

    /// Taken today, steps, heart rate: three figures from the record. A missing value is a dash.
    private var heroStats: some View {
        let total = doses.today.count
        return AdaptiveStack(spacing: 12, alignment: .top) {
            heroFigure(value: total == 0 ? nil : "\(doses.takenCount)/\(total)", caption: "today.taken_label")
            heroFigure(value: vm.stepsLatest.map { $0.steps.formatted(.number.locale(L.locale)) }, caption: "home.steps")
            heroFigure(value: vm.heartRate.map { $0.formatted(.number.locale(L.locale)) }, caption: "home.hr.short")
        }
    }

    private func heroFigure(value: String?, caption: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: value ?? "\u{2013}").font(.nir(.mono, size: 22, relativeTo: .title3)).lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(value == nil ? NirColor.stageDim : NirColor.stageInk)
            Text(caption).font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.stageDim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityValue(value == nil ? Text("state.unknown") : Text(verbatim: ""))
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
            .init(icon: "envelope", title: "home.qa.messages", badge: threads.unreadTotal, identifier: "qa-messages") { app.showMessages() },
            .init(icon: "waveform.path.ecg", title: "home.qa.reading", identifier: "qa-reading") { route = .health },
        ])
    }

    // MARK: today's medicines

    private var overdueCount: Int { doses.today.filter { doses.status($0) == "missed" }.count }

    private func mark(_ d: Dose) -> DoseMark {
        switch doses.status(d) { case "taken": .taken; case "missed": .overdue; case "skipped": .skipped; default: .pending }
    }

    /// Adherence per day for the last week: taken over scheduled, from the API's own dose rows. A day without doses is a gap.
    private var adherenceWeek: [Double?] {
        doses.week.map { day in
            guard !day.doses.isEmpty else { return nil }
            let taken = day.doses.filter { doses.status($0) == "taken" }.count
            return Double(taken) / Double(day.doses.count) * 100
        }
    }

    @ViewBuilder private var medicinesBlock: some View {
        HomeSection(header: SectionHeader("today.meds", action: "home.see_all", perform: { app.tab = 1 })) {
            if !doses.loaded {
                NirSkeletonCard(height: 150)
            } else if doses.today.isEmpty {
                NirGroup { EmptyState("today.empty").padding(.vertical, 8) }
            } else {
                NirCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 16) {
                            NirRing(progress: Double(doses.takenCount) / Double(max(1, doses.today.count)), size: 64, lineWidth: 8) {
                                if !size.isAccessibilitySize {
                                    Text(verbatim: "\(doses.takenCount)/\(doses.today.count)").font(.nir(.mono, size: 14, relativeTo: .footnote)).foregroundStyle(NirColor.ink).minimumScaleFactor(0.6).lineLimit(1)
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("today.meds.count", doses.takenCount, doses.today.count)).font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink)
                                // One line for all of them, instead of one chip on every row.
                                if overdueCount > 0 { Text(L.t("today.not_taken", overdueCount)).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                            }
                            Spacer(minLength: 0)
                            if !size.isAccessibilitySize, adherenceWeek.compactMap({ $0 }).count >= 2 { NirBars(values: adherenceWeek, height: 40).frame(width: 84) }
                        }
                        .accessibilityElement(children: .combine)
                        ForEach(DayPart.allCases) { part in
                            let rows = doses.today.filter { DayPart.of($0.scheduledAt) == part }
                            if !rows.isEmpty {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(part.key).font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.6).textCase(.uppercase).foregroundStyle(NirColor.dim).padding(.top, 6)
                                    ForEach(rows) { d in
                                        TimelineRow(mark: mark(d), title: "\(d.name) \(d.doseText)", time: Fmt.time(d.scheduledAt),
                                                    onToggle: { withAnimation(reduce ? nil : .smooth(duration: 0.2)) { doses.markTaken(d, toasts: toasts) } },
                                                    onOpen: { Haptic.selection(); doseSheet = d })
                                    }
                                }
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
        let none = vm.vitalsLoaded && vm.stepsLatest == nil && vm.heartRate == nil && vm.sleepHours == nil && vm.bpLatest == nil
        let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return HomeSection(header: SectionHeader("home.week")) {
            if !vm.vitalsLoaded && !app.offline {
                LazyVGrid(columns: cols, spacing: 12) { ForEach(0..<4, id: \.self) { _ in NirSkeletonCard(height: 150) } }
            } else if none {
                Button { route = .health } label: { NirGroup { ListRow(icon: "heart.text.square", title: Text("home.connect")) } }.buttonStyle(.plain).accessibilityIdentifier("connect-health")
            } else {
                LazyVGrid(columns: size.isAccessibilitySize ? [GridItem(.flexible())] : cols, spacing: 12) {
                    NirMetricTile(icon: "figure.walk", title: "home.steps", value: vm.stepsLatest.map { $0.steps.formatted(.number.locale(L.locale)) },
                                  detail: vm.stepsLatest.map { Calendar.current.isDateInToday($0.day) ? L.t("home.steps.unit") : Fmt.dayMonth($0.day) }, action: { route = .health }) {
                        NirBars(values: vm.stepsByDay)
                    }
                    NirMetricTile(icon: "heart.fill", title: "home.hr", value: vm.heartRate.map { $0.formatted(.number.locale(L.locale)) }, unit: "home.hr.bpm", detail: L.t("home.latest"), action: { route = .health }) {
                        NirSpark(points: vm.heartDaily)
                    }
                    NirMetricTile(icon: "moon.fill", title: "home.sleep", value: vm.sleepHours.map { $0.formatted(.number.precision(.fractionLength(1)).locale(L.locale)) }, unit: "home.sleep.h", detail: L.t("home.latest"), action: { route = .health }) {
                        NirBars(values: vm.sleepDaily)
                    }
                    NirMetricTile(icon: "waveform.path.ecg", title: "home.bp", value: vm.bpLatest.map { b in b.dia.map { "\(b.sys)/\($0)" } ?? "\(b.sys)" }, unit: "home.bp.unit", detail: L.t("home.latest"), action: { route = .health }) {
                        NirSpark(points: vm.systolicDaily)
                    }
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

    private func conversationBlock(_ t: ConversationSummary) -> some View {
        HomeSection(header: SectionHeader("home.message", action: "home.see_all", perform: { app.showMessages() })) {
            Button { app.showMessages() } label: {
                NirGroup {
                    ListRow(title: Text(verbatim: t.counterpart.name ?? "\u{2013}"), subtitle: Text(verbatim: t.lastMessage.flatMap { plainText($0.body) } ?? ""), unread: t.unread > 0,
                            leading: { IconDisc(symbol: "bubble.left") }, trailing: { Chevron() })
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
