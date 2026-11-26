import SwiftUI

@Observable @MainActor
final class TodayVM {
    var appointments: [Appointment] = []
    var loading = false

    func load(offline: Bool) async {
        guard !offline else { return }
        loading = true; defer { loading = false }
        appointments = ((try? await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)) ?? []).filter { $0.status == "booked" && $0.startsAt > Date() }.sorted { $0.startsAt < $1.startsAt }
    }
}

/// Today: one calm column. Greeting, anything that needs you, the next dose, Ask Nirmaya, today's medicines, the next appointment.
/// Everything else lives in its own tab. The bar above is empty on purpose: the title is the greeting.
struct TodayView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages
    @Environment(ProfileStore.self) private var profiles
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var vm = TodayVM()

    private var firstName: String { (profiles.profile?.name ?? session.user?.name ?? "").split(separator: " ").first.map(String.init) ?? "" }
    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return L.t(h < 12 ? "today.good_morning" : (h < 17 ? "today.good_afternoon" : "today.good_evening"), firstName)
    }
    private var dateLine: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale)) }

    var body: some View {
        ScreenScroll(spacing: KitLayout.sectionGap) {
            header.riseIn(index: 0)

            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? app.offlineSince ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await refresh() } } }
                if !app.flags.isEmpty { safetyBanner }
                MessagesBanner()
                hero
                if doses.waiting > 0 { Notice(verbatim: L.t("offline.waiting", doses.waiting)) }
                AskCard()
            }
            .riseIn(index: 1)

            if !doses.today.isEmpty { checklist.riseIn(index: 2) }
            if let a = vm.appointments.first { appointment(a).riseIn(index: 3) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await refresh()
            await HealthSyncCenter.shared.syncOnOpen(app)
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

    /// The greeting in the serif, the date under it, the person's picture at the trailing edge. The picture is not a button:
    /// the profile lives in one place, the first row of More.
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: greeting).font(.display(32, relativeTo: .largeTitle)).tracking(-32 * 0.01).foregroundStyle(NirColor.ink)
                    .lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(verbatim: dateLine).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
            }
            Spacer(minLength: 8)
            AvatarView(seed: profiles.profile?.avatarSeed, name: profiles.profile?.name ?? session.user?.name ?? "", size: 48)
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

    // MARK: next dose

    @ViewBuilder private var hero: some View {
        if doses.today.isEmpty && doses.loaded {
            KitPanel { EmptyState("today.empty") }
        } else if doses.allTaken {
            ColorField(NirColor.hero, padding: 20) {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(NirColor.onField)
                        .frame(width: 44, height: 44).background(NirColor.mint, in: Circle()).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("today.all_done").nirType(NirType.h3).fixedSize(horizontal: false, vertical: true)
                        Text(L.t("today.all_taken", doses.takenCount, doses.today.count)).font(.ui(14, relativeTo: .subheadline))
                    }
                    Spacer(minLength: 0)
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
        return ColorField(NirColor.hero, padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(missed ? "today.missed_dose" : "today.next_dose").nirType(NirType.label).foregroundStyle(NirColor.pine)
                    Spacer(minLength: 8)
                    Text(verbatim: Fmt.time(due)).font(.figure(14, relativeTo: .subheadline)).foregroundStyle(NirColor.pine).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "\(d.name) \(d.doseText)").nirType(NirType.h2).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: missed ? L.t("today.missed_figure") : relative(due)).font(.ui(16, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.pine)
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
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(L.t("today.hero.a11y", d.name, d.doseText, relative(due))))
    }

    private func relative(_ due: Date) -> String {
        let m = Int((due.timeIntervalSinceNow / 60).rounded(.up))
        if m <= 0 { return L.t("today.now") }
        if m < 60 { return L.t("today.in_min", m) }
        return L.t("today.in_hours", m / 60, m % 60)
    }

    // MARK: today's medicines

    private var checklist: some View {
        VStack(alignment: .leading, spacing: KitLayout.headGap) {
            KitSectionHead("today.meds", caption: L.t("today.meds.count", doses.takenCount, doses.today.count))
            RowGroup {
                ForEach(doses.today.prefix(6)) { d in checkRow(d) }
            }
        }
    }

    private func checkRow(_ d: Dose) -> some View {
        let st = doses.status(d)
        let open = st == "pending" || st == "missed"
        return Button {
            if open { withAnimation(NirMotion.standard(reduceMotion: reduce)) { doses.markTaken(d, toasts: toasts) } }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(st == "taken" ? NirColor.mint : Color.clear)
                    Circle().strokeBorder(st == "taken" ? NirColor.pine : (st == "missed" ? NirColor.ink : NirColor.line), style: StrokeStyle(lineWidth: 1.5, dash: st == "missed" ? [3, 3] : []))
                    if st == "taken" { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(NirColor.onField) }
                    if st == "skipped" { Image(systemName: "minus").font(.system(size: 12, weight: .bold)).foregroundStyle(NirColor.dim2) }
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(d.name) \(d.doseText)").font(.ui(16, .uiMedium, relativeTo: .callout))
                        .foregroundStyle(st == "taken" ? NirColor.dim2 : NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: Fmt.time(d.scheduledAt)).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                }
                Spacer(minLength: 4)
                if st == "missed" { StateChip(.unknown, "dose.missed") }
            }
            .padding(.vertical, 10).frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(d.name) \(d.doseText), \(Fmt.time(d.scheduledAt))"))
        .accessibilityValue(Text(LocalizedStringKey(st == "taken" ? "dose.taken" : (st == "missed" ? "dose.missed" : "dose.later"))))
        .accessibilityHint(open ? Text(L.t("dose.mark_taken_named", d.name)) : Text(verbatim: ""))
        .accessibilityAddTraits(st == "taken" ? .isSelected : [])
    }

    // MARK: next appointment

    private func appointment(_ a: Appointment) -> some View {
        VStack(alignment: .leading, spacing: KitLayout.headGap) {
            KitSectionHead("today.next_appt")
            NavigationLink { AppointmentsView() } label: {
                RowGroup {
                    Row(icon: "calendar", title: Text(verbatim: a.doctor ?? L.t("appt.title")), subtitle: Text(verbatim: "\(Fmt.weekdayDayMonth(a.startsAt)), \(Fmt.time(a.startsAt))")) { Chevron() }
                }
            }.buttonStyle(.plain)
        }
    }
}

/// The one way into the assistant: a deep pine card with the mascot. It opens the assistant full screen.
struct AskCard: View {
    @Environment(AppState.self) private var app
    @State private var engine = NirmayaMascotEngine()

    var body: some View {
        Button { Haptic.selection(); app.showAsk = true } label: {
            HStack(spacing: 14) {
                NirmayaMascotView(size: 52, engine: engine) { OrbSignal(needsYou: !app.flags.isEmpty) }
                    .frame(width: 92, height: 92).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("today.ask.title").font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.stageInk).fixedSize(horizontal: false, vertical: true)
                    Text("today.ask.sub").font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.stageDim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "mic.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(NirColor.onField)
                    .frame(width: 40, height: 40).background(NirColor.mint, in: Circle()).accessibilityHidden(true)
            }
            .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NirColor.stage, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.kitPress)
        .accessibilityLabel(Text("tab.ask.a11y"))
        .accessibilityHint(Text("today.ask.sub"))
        .accessibilityIdentifier("ask-card")
    }
}
