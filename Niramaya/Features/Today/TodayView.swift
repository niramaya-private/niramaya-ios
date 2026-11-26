import SwiftUI

@Observable @MainActor
final class TodayVM {
    var appointments: [Appointment] = []
    var care: [CareItem] = []
    var vitals: [VitalSummary] = []
    var loading = false

    func load(offline: Bool) async {
        guard !offline else { return }
        loading = true; defer { loading = false }
        appointments = ((try? await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)) ?? []).filter { $0.status == "booked" && $0.startsAt > Date() }.sorted { $0.startsAt < $1.startsAt }
        care = ((try? await APIClient.shared.get("/api/patients/me/care-plan", as: CarePlan.self))?.items ?? []).filter { $0.status == "pending" }
        vitals = (try? await APIClient.shared.get("/api/patients/me/vitals/summary", as: [VitalSummary].self)) ?? []
    }

    func vital(_ type: String) -> VitalSummary? { vitals.first { $0.type == type } }
}

struct TodayView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages
    @Environment(ProfileStore.self) private var profiles
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var vm = TodayVM()
    @State private var showsTitle = false

    private var firstName: String { (profiles.profile?.name ?? session.user?.name ?? "").split(separator: " ").first.map(String.init) ?? "" }
    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return L.t(h < 12 ? "today.good_morning" : (h < 17 ? "today.good_afternoon" : "today.good_evening"), firstName)
    }
    private var dateLine: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitLayout.sectionGap) {
                KitPageTitle(verbatim: greeting, meta: dateLine)
                    .padding(.top, KitLayout.titleTop)
                    .riseIn(index: 0)

                VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                    if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? app.offlineSince ?? Date()))) }
                    if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await refresh() } } }
                    if !app.flags.isEmpty { safetyBanner }
                    MessagesBanner()
                    hero
                    if doses.waiting > 0 { Notice(verbatim: L.t("offline.waiting", doses.waiting)) }
                }
                .riseIn(index: 1)

                upcoming.riseIn(index: 2)
                healthToday.riseIn(index: 3)
                insight.riseIn(index: 4)
            }
            .padding(.horizontal, KitLayout.gutter)
            .padding(.bottom, 120)
            .containerRelativeFrame(.horizontal)
        }
        .scrollIndicators(.hidden)
        .background(NirColor.background)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 64 } action: { _, now in showsTitle = now }
        .navigationTitle("tab.today")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { app.tab = 4 } label: { AvatarView(seed: profiles.profile?.avatarSeed, name: profiles.profile?.name ?? session.user?.name ?? "", size: 32).frame(minWidth: 44, minHeight: 44) }
                    .accessibilityLabel(Text("tab.more")).accessibilityIdentifier("today-avatar")
            }
            ToolbarItem(placement: .principal) {
                Text(verbatim: dateLine).font(.ui(15, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink)
                    .opacity(showsTitle ? 1 : 0).accessibilityHidden(!showsTitle)
                    .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.16), value: showsTitle)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { app.tab = 2 } label: { Label("tab.ask", systemImage: "sparkles") }
            }
        }
        .task {
            await refresh()
            await HealthSyncCenter.shared.syncOnOpen(app); await vm.load(offline: app.offline)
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

    // MARK: hero

    @ViewBuilder private var hero: some View {
        if doses.today.isEmpty && doses.loaded {
            emptyDay
        } else if doses.allTaken {
            ColorField(NirColor.green, padding: 20, waves: true) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).frame(width: 30, height: 30).overlay(Circle().strokeBorder(NirColor.onField, lineWidth: 1.5))
                        Text(L.t("today.all_taken", doses.takenCount, doses.today.count)).font(.ui(14.5, .uiMedium, relativeTo: .subheadline))
                    }
                    Text("today.all_done").nirType(NirType.h2).padding(.top, 14)
                    Text("today.all_taken.sub").font(.ui(15, relativeTo: .body)).fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if let d = doses.next {
            heroCard(d)
        } else {
            KitPanel { Skeleton(height: 120) }
        }
    }

    private func heroCard(_ d: Dose) -> some View {
        let due = doses.due(d)
        let missed = doses.status(d) == "missed"
        let parts = figureParts(due)
        return ColorField(NirColor.pink, padding: 20, waves: true) {
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { heroLabel(missed); Spacer(minLength: 0); heroTime(due) }
                    VStack(alignment: .leading, spacing: 8) { heroLabel(missed); heroTime(due) }
                }
                if missed {
                    Text("today.missed_figure").nirType(NirType.h1).padding(.top, 18)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: parts.number)
                            .font(.nirFixed(.mono, size: 84)).tracking(-84 * 0.04)
                            .lineLimit(1).minimumScaleFactor(0.5)
                            .contentTransition(.numericText())
                        if let unit = parts.unit { Text(verbatim: unit).font(.ui(20, .uiMedium, relativeTo: .title3)) }
                    }
                    .padding(.top, 14)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(relative(due)))
                }
                Text(verbatim: "\(d.name) \(d.doseText)")
                    .nirType(NirType.h3).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                if missed {
                    FieldWindow {
                        Text("meds.missed_help").font(.ui(13.5, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.onField).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 14)
                }
                AdaptiveStack(spacing: 10) {
                    Button { withAnimation(reduce ? NirMotion.quick(reduceMotion: true) : NirMotion.standard()) { doses.markTaken(d, toasts: toasts) } } label: {
                        Label("dose.taken", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.kit(.primary, fullWidth: true))
                    .accessibilityIdentifier("take-\(d.name)")
                    if missed {
                        Button { Task { await doses.markSkipped(d) } } label: { Text("today.skip").frame(maxWidth: .infinity) }
                            .buttonStyle(.kit(.secondary, fullWidth: true))
                    } else {
                        Button { doses.snooze(d, toasts: toasts) } label: { Text("today.snooze").frame(maxWidth: .infinity) }
                            .buttonStyle(.kit(.secondary, fullWidth: true))
                    }
                }
                .padding(.top, 18)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L.t("today.hero.a11y", d.name, d.doseText, relative(due))))
    }

    private func heroLabel(_ missed: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: missed ? "clock.badge.questionmark" : "pills.fill").font(.system(size: 14, weight: .bold))
                .frame(width: 30, height: 30).overlay(Circle().strokeBorder(NirColor.onField, lineWidth: 1.5))
            Text(missed ? "today.missed_dose" : "today.next_dose").font(.ui(14.5, .uiMedium, relativeTo: .subheadline))
        }
    }

    private func heroTime(_ due: Date) -> some View {
        Text(verbatim: Fmt.time(due)).nirType(NirType.dataCaption).fixedSize()
    }

    /// The figure is the number in "in 25 min" or "in 2 h 5 min", with its unit beside it.
    private func figureParts(_ due: Date) -> (number: String, unit: String?) {
        let m = Int((due.timeIntervalSinceNow / 60).rounded(.up))
        if m <= 0 { return (L.t("today.now"), nil) }
        if m < 60 { return ("\(m)", L.t("today.unit_min")) }
        return (String(format: "%d:%02d", m / 60, m % 60), L.t("today.unit_h"))
    }

    private func relative(_ due: Date) -> String {
        let m = Int((due.timeIntervalSinceNow / 60).rounded(.up))
        if m <= 0 { return L.t("today.now") }
        if m < 60 { return L.t("today.in_min", m) }
        return L.t("today.in_hours", m / 60, m % 60)
    }

    private var emptyDay: some View {
        KitPanel(padding: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("today.empty").nirType(NirType.h3).fixedSize(horizontal: false, vertical: true)
                if let a = vm.appointments.first {
                    Text(L.t("today.next_appt_line", Fmt.weekdayDayMonth(a.startsAt), Fmt.time(a.startsAt))).font(.ui(15)).foregroundStyle(NirColor.dim2)
                }
            }
        }
    }

    // MARK: upcoming

    @ViewBuilder private var upcoming: some View {
        let tests = vm.care.filter { $0.kind == "test" }
        if vm.appointments.first != nil || !tests.isEmpty {
            VStack(alignment: .leading, spacing: KitLayout.headGap) {
                KitSectionHead("today.upcoming")
                RowGroup {
                    if let a = vm.appointments.first {
                        NavigationLink { AppointmentsView() } label: {
                            Row(icon: "calendar", title: Text(verbatim: a.doctor ?? L.t("appt.title")), subtitle: Text(verbatim: "\(Fmt.weekdayDayMonth(a.startsAt)), \(Fmt.time(a.startsAt))")) { Chevron() }
                        }.buttonStyle(.plain)
                    }
                    ForEach(tests.prefix(2)) { t in
                        NavigationLink { RecordsView(initial: .results) } label: {
                            Row(icon: "testtube.2", title: Text(L.t("today.test_due", t.text)), subtitle: t.dueOn.map { Text(L.t("today.by_date", Fmt.weekdayDayMonth($0))) }) { Chevron() }
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: health today

    private var healthToday: some View {
        let steps = vm.vital("steps"), hr = vm.vital("heart_rate"), sleep = vm.vital("sleep_hours")
        return VStack(alignment: .leading, spacing: KitLayout.headGap) {
            KitSectionHead("today.health", caption: app.lastHealthSync.map { L.t("health.last_synced", Fmt.ago($0)) } ?? L.t("health.never_synced"))
            HStack(spacing: KitLayout.stackGap) {
                FieldTile(fill: steps == nil ? NirColor.wash : NirColor.blue, title: "vital.steps", figure: steps.map { Int($0.latest.value).formatted() }, caption: nil, progress: steps.map { min($0.latest.value / 6000, 1) }, symbol: "figure.walk")
                FieldTile(fill: hr == nil ? NirColor.wash : NirColor.pink, title: "vital.heart_rate", figure: hr.map { Int($0.latest.value).formatted() }, caption: nil, progress: nil, symbol: "heart")
                FieldTile(fill: sleep == nil ? NirColor.wash : NirColor.blue, title: "vital.sleep_hours", figure: sleep.map { $0.latest.value.formatted(.number.precision(.fractionLength(0...1))) + " h" }, caption: nil, progress: sleep.map { min($0.latest.value / 8, 1) }, symbol: "moon")
            }
            if steps == nil && hr == nil && sleep == nil {
                Text("today.health.nodata").font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            }
            NavigationLink { HealthStatusView() } label: {
                Row(icon: "heart.text.square", title: Text("health.connect")) { Chevron() }
                    .padding(.horizontal, 14).nativeCard()
            }.buttonStyle(.kitPress)
        }
    }

    // MARK: insight

    @ViewBuilder private var insight: some View {
        if let i = vm.care.first(where: { $0.kind != "test" }) ?? vm.care.first {
            VStack(alignment: .leading, spacing: KitLayout.headGap) {
                KitSectionHead("today.insight")
                KitPanel {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(verbatim: i.text).font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) { TagChip(text: Text(L.t("source.care_plan")), icon: "doc.text"); StateChip(.confirmed) }
                    }
                }
            }
        }
    }
}
