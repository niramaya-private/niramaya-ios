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
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var vm = TodayVM()
    @State private var arrived = false

    private var firstName: String { (session.user?.name ?? "").split(separator: " ").first.map(String.init) ?? "" }
    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return L.t(h < 12 ? "today.good_morning" : (h < 17 ? "today.good_afternoon" : "today.good_evening"), firstName)
    }
    private var mascot: NirmayaState {
        if Calendar.current.component(.hour, from: Date()) >= 22 { return .sleeping }
        return doses.allTaken ? .done : .idle
    }

    var body: some View {
        ScreenScroll(spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale))).font(.eyebrow).textCase(.uppercase).tracking(0.6).foregroundStyle(Color.muted).accessibilityHidden(true)
                PageHeader(eyebrow: nil, title: Text(verbatim: greeting), subtitle: nil, trailing: AnyView(
                    NirmayaOrb(state: mascot, size: 60).scaleEffect(arrived || reduce ? 1 : 0.6).opacity(arrived || reduce ? 1 : 0)
                ))
            }

            if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? app.offlineSince ?? Date()))) }
            if let e = doses.error { Notice(verbatim: e, severity: .check) { Task { await refresh() } } }

            if !app.flags.isEmpty {
                Button { app.showSafetyNotice = true } label: {
                    SeverityBanner(severity: .check, title: Text(L.t("today.doctor_needs", app.flags.count)), message: Text("today.doctor_needs.sub")) { Chevron() }
                }.buttonStyle(.plain).accessibilityHint(Text("today.doctor_needs.hint"))
            }

            hero
            upcoming
            healthToday
            insight
            if doses.waiting > 0 { Notice(verbatim: L.t("offline.waiting", doses.waiting)) }
        }
        .navigationBarHidden(true)
        .task {
            await refresh()
            withAnimation(Motion.spring) { arrived = true }
            await HealthSyncCenter.shared.syncOnOpen(app); await vm.load(offline: app.offline)
            if let n = Launch.value("-take"), let d = doses.today.first(where: { $0.name == n && doses.status($0) != "taken" }) { doses.markTaken(d, toasts: toasts) }
        }
        .refreshable { await refresh(); await HealthSyncCenter.shared.syncOnOpen(app, force: true) }
    }

    private func refresh() async {
        await doses.load(offline: app.offline)
        await vm.load(offline: app.offline)
        await app.loadFlags()
    }

    // MARK: hero

    @ViewBuilder private var hero: some View {
        if doses.today.isEmpty && doses.loaded {
            emptyDay
        } else if doses.allTaken {
            Card(fill: .neem50, stroke: .neem300) {
                HStack(spacing: Space.m) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 28)).foregroundStyle(Color.accentText).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("today.all_taken", doses.takenCount, doses.today.count)).font(.display(26, relativeTo: .title2)).foregroundStyle(Color.ink)
                        Text("today.all_taken.sub").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted)
                    }
                }
            }
        } else if let d = doses.next {
            heroCard(d)
        } else {
            Card { Text("today.loading").foregroundStyle(Color.muted) }.redacted(reason: .placeholder)
        }
    }

    private func heroCard(_ d: Dose) -> some View {
        let due = doses.due(d)
        let missed = doses.status(d) == "missed"
        return VStack(alignment: .leading, spacing: Space.m) {
            Text(missed ? "today.missed_dose" : "today.next_dose").font(.eyebrow).textCase(.uppercase).tracking(0.6).foregroundStyle(Color.muted)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: missed ? L.t("today.missed_figure") : relative(due)).font(.display(46, relativeTo: .largeTitle)).foregroundStyle(Color.ink).minimumScaleFactor(0.6).lineLimit(2)
                Rectangle().fill(Color.saffron).frame(width: 140, height: 4).clipShape(Capsule())
            }
            Text(verbatim: "\(d.name) \(d.doseText)").font(.data(19, .medium, relativeTo: .title3)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
            Text(L.t("today.at_time", Fmt.time(due))).font(.bodyUI).foregroundStyle(Color.muted)
            if missed { Text("meds.missed_help").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.check).fixedSize(horizontal: false, vertical: true) }
            AdaptiveStack(spacing: Space.m) {
                Button { withAnimation(reduce ? Motion.quick : Motion.settleLong) { doses.markTaken(d, toasts: toasts) } } label: {
                    Label("dose.taken", systemImage: "checkmark")
                }.buttonStyle(.primary).accessibilityIdentifier("take-\(d.name)")
                if missed { Button { Task { await doses.markSkipped(d) } } label: { Text("today.skip") }.buttonStyle(.secondary) }
                else { Button { doses.snooze(d, toasts: toasts) } label: { Text("today.snooze") }.buttonStyle(.secondary) }
            }
        }
        .padding(Space.l).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.saffron50, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.saffron.opacity(0.8), lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L.t("today.hero.a11y", d.name, d.doseText, relative(due))))
    }

    private func relative(_ due: Date) -> String {
        let m = Int((due.timeIntervalSinceNow / 60).rounded(.up))
        if m <= 0 { return L.t("today.now") }
        if m < 60 { return L.t("today.in_min", m) }
        return L.t("today.in_hours", m / 60, m % 60)
    }

    private var emptyDay: some View {
        VStack(spacing: Space.m) {
            NirmayaView(state: .idle, size: 150)
            Text("today.empty").font(.display(26, relativeTo: .title2)).foregroundStyle(Color.ink).multilineTextAlignment(.center)
            if let a = vm.appointments.first { Text(L.t("today.next_appt_line", Fmt.weekdayDayMonth(a.startsAt), Fmt.time(a.startsAt))).font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center) }
        }.frame(maxWidth: .infinity).padding(.vertical, Space.l)
    }

    // MARK: upcoming

    @ViewBuilder private var upcoming: some View {
        let tests = vm.care.filter { $0.kind == "test" }
        if vm.appointments.first != nil || !tests.isEmpty {
            SectionLabel("today.upcoming")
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

    // MARK: health today

    @ViewBuilder private var healthToday: some View {
        SectionLabel("today.health")
        Card {
            let steps = vm.vital("steps"), hr = vm.vital("heart_rate"), sleep = vm.vital("sleep_hours")
            let hasAny = steps != nil || hr != nil || sleep != nil
            AdaptiveStack(spacing: Space.l, alignment: .top) {
                ring("figure.walk", "vital.steps", steps.map { Int($0.latest.value).formatted() }, steps.map { min($0.latest.value / 6000, 1) })
                ring("heart", "vital.heart_rate", hr.map { Int($0.latest.value).formatted() }, hr != nil ? 1 : nil)
                ring("moon", "vital.sleep_hours", sleep.map { $0.latest.value.formatted(.number.precision(.fractionLength(0...1))) + " h" }, sleep.map { min($0.latest.value / 8, 1) })
            }
            if !hasAny {
                Text("today.health.nodata").font(.bodyUI).foregroundStyle(Color.muted)
                NavigationLink { HealthStatusView() } label: { Text("health.connect") }.buttonStyle(.secondary)
            }
            NavigationLink { HealthStatusView() } label: {
                HStack {
                    Text(app.lastHealthSync.map { L.t("health.last_synced_apple", Fmt.ago($0)) } ?? L.t("health.never_synced")).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.accentText).multilineTextAlignment(.leading)
                    Spacer(); Chevron()
                }.frame(minHeight: Space.target)
            }.buttonStyle(.plain)
        }
    }

    private func ring(_ icon: String, _ label: String, _ value: String?, _ progress: Double?) -> some View {
        VStack(spacing: Space.xs) {
            MiniRing(icon: icon, progress: value == nil ? nil : progress)
            Text(verbatim: L.t(label)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            if let value { Text(verbatim: value).font(.data(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.ink) }
            else { Text("health.nodata_short").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.unknown) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: L.t(label)))
        .accessibilityValue(Text(verbatim: value ?? L.t("health.nodata_short")))
    }

    // MARK: insight

    @ViewBuilder private var insight: some View {
        if let i = vm.care.first(where: { $0.kind != "test" }) ?? vm.care.first {
            Card(title: "today.insight") {
                Text(verbatim: i.text).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.s) { SourceChip(text: L.t("source.care_plan")); StateChip(.confirmed) }
            }
        }
    }
}
