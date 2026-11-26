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
        appointments = ((try? await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)) ?? []).filter { $0.status == "booked" && $0.startsAt > Date() }.sorted { $0.startsAt < $1.startsAt }
        plan = (try? await APIClient.shared.get("/api/patients/me/care-plan", as: CarePlan.self))?.items ?? plan
        vitals = (try? await APIClient.shared.get("/api/patients/me/vitals?days=7&limit=400", as: [VitalRow].self)) ?? vitals
        vitalsLoaded = true
    }

    /// The first open item of the signed care plan.
    var goal: CareItem? { plan.first { $0.status != "done" } }

    // Sums and latest values of what the API returned. Nothing is judged here.
    var stepsToday: Int? {
        let t = vitals.filter { $0.type == "steps" && Calendar.current.isDateInToday($0.measuredAt) }
        return t.isEmpty ? nil : Int(t.reduce(0) { $0 + $1.value }.rounded())
    }
    var heartRate: Int? { vitals.filter { $0.type == "heart_rate" }.max { $0.measuredAt < $1.measuredAt }.map { Int($0.value.rounded()) } }
    var sleepHours: Double? { vitals.filter { $0.type == "sleep_hours" }.max { $0.measuredAt < $1.measuredAt }?.value }
}

private enum TodayRoute: Hashable { case health }

/// Today answers one question: what do I do now. Greeting, the next thing, four quick tiles, today's medicines by time of day,
/// the week's health, the next appointment, the latest message, the goal of the day. Everything else lives in its own tab.
struct TodayView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages
    @Environment(ProfileStore.self) private var profiles
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var vm = TodayVM()
    @State private var route: TodayRoute?

    private var firstName: String { (profiles.profile?.name ?? session.user?.name ?? "").split(separator: " ").first.map(String.init) ?? "" }
    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return L.t(h < 12 ? "today.good_morning" : (h < 17 ? "today.good_afternoon" : "today.good_evening"), firstName)
    }
    private var dateLine: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale)) }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            header.riseIn(index: 0)

            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? app.offlineSince ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await refresh() } } }
                if !app.flags.isEmpty { safetyBanner }
                hero
                if doses.waiting > 0 { Notice(verbatim: L.t("offline.waiting", doses.waiting)) }
            }
            .riseIn(index: 1)

            quickActions.riseIn(index: 2)
            medicinesBlock.riseIn(index: 3)
            weekBlock.riseIn(index: 4)
            if let a = vm.appointments.first { appointmentBlock(a).riseIn(index: 5) }
            if let m = messages.items.first { messageBlock(m).riseIn(index: 6) }
            if let g = vm.goal { goalBlock(g).riseIn(index: 7) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $route) { _ in HealthStatusView() }
        .task {
            await refresh()
            await HealthSyncCenter.shared.syncOnOpen(app)
            if Launch.open == "reading" { route = .health }
            if let n = Launch.value("-take"), let d = doses.today.first(where: { $0.name == n && doses.status($0) != "taken" }) { doses.markTaken(d, toasts: toasts) }
        }
        .refreshable { await refresh(); await HealthSyncCenter.shared.syncOnOpen(app, force: true) }
    }

    private func refresh() async {
        await doses.load(offline: app.offline)
        await vm.load(offline: app.offline)
        await app.loadFlags()
        await messages.load(offline: app.offline)
    }

    // MARK: header

    /// The person's picture, the date, and the greeting in the serif. The picture is not a button: the profile lives in the first row of More.
    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            AvatarView(seed: profiles.profile?.avatarSeed, name: profiles.profile?.name ?? session.user?.name ?? "", size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: dateLine).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).lineLimit(1).minimumScaleFactor(0.8)
                Text(verbatim: greeting).font(.display(28, relativeTo: .largeTitle)).tracking(-0.3).foregroundStyle(NirColor.ink)
                    .lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: safety

    private var safetyBanner: some View {
        Button { app.showSafetyNotice = true } label: {
            SeverityBanner(severity: .check, title: Text(L.t("today.doctor_needs", app.flags.count)), message: Text("today.doctor_needs.sub")) {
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
            NirCard(tint: NirColor.hero) {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(NirColor.onField)
                        .frame(width: 44, height: 44).background(NirColor.mint, in: Circle()).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("today.all_done").font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        Text(L.t("today.all_taken", doses.takenCount, doses.today.count)).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.pine)
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            EmptyCard("today.empty")
        }
    }

    private func heroLabel(_ kind: LocalizedStringKey, icon: String, time: String) -> some View {
        AdaptiveStack(spacing: 4, alignment: .firstTextBaseline) {
            Label { Text("home.next_up").nirType(NirType.label) } icon: { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                .foregroundStyle(NirColor.pine)
            Spacer(minLength: 8)
            Text(verbatim: time).font(.figure(14, relativeTo: .subheadline)).foregroundStyle(NirColor.pine)
        }
        .accessibilityElement(children: .combine)
    }

    private func doseHero(_ d: Dose) -> some View {
        let due = doses.due(d)
        let missed = doses.status(d) == "missed"
        return NirCard(tint: NirColor.hero, padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                heroLabel("home.kind.dose", icon: "pills", time: Fmt.time(due))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(d.name) \(d.doseText)").font(.display(26, relativeTo: .title2)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: missed ? L.t("today.missed_figure") : relative(due)).font(.ui(16, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.pine)
                }
                AdaptiveStack(spacing: 10) {
                    Button { withAnimation(reduce ? nil : .smooth(duration: 0.25)) { doses.markTaken(d, toasts: toasts) } } label: {
                        Label("home.take_now", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("take-\(d.name)")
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
        NirCard(tint: NirColor.hero, padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                heroLabel("home.kind.appt", icon: "calendar", time: Fmt.time(a.startsAt))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: a.doctor ?? L.t("appt.title")).font(.display(26, relativeTo: .title2)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)).font(.ui(16, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.pine)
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
        TileRow {
            QuickActionTile(icon: "sparkles", title: "home.qa.ask", id: "ask-card") { app.showAsk = true }
            QuickActionTile(icon: "qrcode", title: "home.qa.qr", id: "qa-qr") { app.showShare = true }
            QuickActionTile(icon: "envelope", title: "home.qa.messages", badge: messages.unread, id: "qa-messages") { app.showMessages() }
            QuickActionTile(icon: "waveform.path.ecg", title: "home.qa.reading", id: "qa-reading") { route = .health }
        }
        .accessibilityElement(children: .contain)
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
                EmptyCard("today.empty")
            } else {
                NirCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 16) {
                            ProgressRing(progress: Double(doses.takenCount) / Double(max(1, doses.today.count)), size: 64, lineWidth: 8) {
                                Text(verbatim: "\(doses.takenCount)/\(doses.today.count)").font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(L.t("today.meds.count", doses.takenCount, doses.today.count)).font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink)
                                Text(verbatim: summaryLine).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        KitHairline()
                        ForEach(DayPart.allCases) { part in
                            let rows = doses.today.filter { DayPart.of($0.scheduledAt) == part }
                            if !rows.isEmpty {
                                VStack(alignment: .leading, spacing: 0) {
                                    DayPartLabel(part: part).padding(.bottom, 2)
                                    ForEach(rows) { d in
                                        TimelineRow(mark: mark(d), title: "\(d.name) \(d.doseText)", time: Fmt.time(d.scheduledAt), onToggle: {
                                            withAnimation(reduce ? nil : .smooth(duration: 0.25)) { doses.markTaken(d, toasts: toasts) }
                                        })
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var summaryLine: String {
        if doses.allTaken { return L.t("today.all_taken.sub") }
        if overdueCount > 0 { return L.t("home.progress.overdue", overdueCount) }
        return L.t("home.progress.left", doses.today.count - doses.takenCount)
    }

    // MARK: health this week

    private var weekBlock: some View {
        let none = vm.vitalsLoaded && vm.stepsToday == nil && vm.heartRate == nil && vm.sleepHours == nil
        return HomeSection(header: SectionHeader("home.week")) {
            if !vm.vitalsLoaded && !app.offline {
                TileRow { ForEach(0..<3, id: \.self) { _ in NirCard { Skeleton(height: 56) } } }
            } else {
                TileRow(wide: 1) {
                    StatTile(icon: "figure.walk", title: "home.steps", value: vm.stepsToday.map { $0.formatted(.number.locale(L.locale)) }, unit: "home.steps.unit")
                    StatTile(icon: "heart", title: "home.hr", value: vm.heartRate.map { $0.formatted(.number.locale(L.locale)) }, unit: "home.hr.unit")
                    StatTile(icon: "bed.double", title: "home.sleep", value: vm.sleepHours.map { $0.formatted(.number.precision(.fractionLength(1)).locale(L.locale)) }, unit: "home.sleep.unit")
                }
                if none {
                    Button { route = .health } label: {
                        NirCard {
                            ListRow(icon: "heart.text.square", title: Text("home.connect"), subtitle: Text("home.connect.sub"))
                        }
                    }.buttonStyle(.kitPress).accessibilityIdentifier("connect-health")
                }
            }
        }
    }

    // MARK: appointment, message, goal

    private func appointmentBlock(_ a: Appointment) -> some View {
        HomeSection(header: SectionHeader("today.next_appt", action: "home.see_all", perform: { openCare(.appointments) })) {
            Button { openCare(.appointments) } label: {
                NirCard {
                    ListRow(title: Text(verbatim: a.doctor ?? L.t("appt.title")), subtitle: Text(verbatim: "\(Fmt.weekdayDayMonth(a.startsAt)), \(Fmt.time(a.startsAt))"),
                            leading: { IconDisc(symbol: "calendar") }, trailing: { Chevron() })
                }
            }.buttonStyle(.kitPress)
        }
    }

    private func messageBlock(_ m: DoctorMessage) -> some View {
        HomeSection(header: SectionHeader("home.message", action: "home.see_all", perform: { app.showMessages() })) {
            Button { app.showMessages() } label: {
                NirCard(tint: m.isUnread ? NirColor.hero : nil) {
                    ListRow(title: Text(verbatim: DoctorMessage.plain(m.title) ?? ""), subtitle: Text(verbatim: m.previewText), unread: m.isUnread,
                            leading: { IconDisc(symbol: m.kindIcon, fill: m.isUnread ? NirColor.surface : NirColor.wash) }, trailing: { Chevron() })
                }
            }.buttonStyle(.kitPress).accessibilityIdentifier("messages-banner")
        }
    }

    private func goalBlock(_ g: CareItem) -> some View {
        HomeSection(header: SectionHeader("home.goal")) {
            NirCard {
                VStack(alignment: .leading, spacing: 12) {
                    StateChip(.confirmed, "care.chip_confirmed")
                    Text(verbatim: g.text).font(.ui(17, .uiMedium, relativeTo: .headline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    Button { Task { try? await APIClient.shared.fire("PATCH", "/api/care-items/\(g.id)", body: ["status": "done"]); Haptic.success(); await vm.load(offline: app.offline) } } label: {
                        Label("home.goal.done", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }.buttonStyle(.kit(.secondary, fullWidth: true))
                }
            }
        }
    }
}
