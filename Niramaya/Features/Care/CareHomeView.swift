import SwiftUI

/// What a card in Care opens in the shared bottom sheet.
private struct CareDetail: Identifiable {
    let id: String
    let icon: String
    let title: String
    let lines: [String]
    let state: String?
    let primary: LocalizedStringKey
    let action: () -> Void
}

private enum CareHomeRoute: Hashable { case appointments, tasks, refills, referrals, caregivers, records }

/// Care at a glance, in three sections: Coming up (visits), To do (follow ups, refills, care plan) and Care team (referrals, people who see my
/// record). Every card says its state in words, opens the same bottom sheet, and has one primary action. The full record (visit notes, results,
/// prescriptions, documents, vaccinations) is one tap away behind "Your records".
struct CareHomeView: View {
    @Environment(ToastCenter.self) private var toasts
    @Environment(AppState.self) private var app
    @Environment(TasksStore.self) private var tasks
    @Environment(ReferralsStore.self) private var referrals
    @Environment(CaregiverStore.self) private var caregivers
    @State private var appts: [Appointment] = []
    @State private var apptsLoaded = false
    @State private var refills = RefillsVM()
    @State private var plan: [CareItem] = []
    @State private var detail: CareDetail?
    @State private var route: CareHomeRoute?

    private var upcoming: [Appointment] { appts.filter(\.isUpcoming).sorted { $0.startsAt < $1.startsAt } }

    /// One line per thing to do: late and open follow ups, refill requests (waiting, or answered in the last two weeks), open care plan items.
    private struct Todo: Identifiable { let id: String; let icon: String; let title: String; let state: String; let late: Bool; let open: () -> Void }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("care.page_title", subtitle: "care.sub", icon: "cross.case")
            Button { Haptic.selection(); route = .records } label: { RichRow(icon: "folder", title: Text("care2.records"), subtitle: Text("records.sub")).padding(.horizontal, 14).frame(maxWidth: .infinity).nirLayered() }
                .buttonStyle(.kitPress).accessibilityIdentifier("care-records")
            if app.offline { Notice("records.offline", severity: .info) }
            comingUp
            toDo
            careTeam
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $route) { r in
            switch r {
            case .appointments: AppointmentsView()
            case .tasks: TasksView()
            case .refills: RefillsView()
            case .referrals: ReferralsView()
            case .caregivers: CaregiversView()
            case .records: RecordsView(pushed: true)
            }
        }
        .nirSheet(item: $detail) { d in CareSheet(detail: d) { detail = nil } }
        .task { await load() }
        .refreshable { await load() }
        .onRealtime { e in switch e { case .appointment, .notification, .taskUpdate, .refillUpdate, .prescriptionUpdate, .resultUpdate, .resync: await load(); default: break } }
        .onChange(of: app.care) { _, c in consume(c) }
        .onChange(of: app.careLink) { _, _ in consumeLink() }
        .onAppear { consume(app.care) }
    }

    /// A deep link or a launch flag chose a part of Care: go there, then forget it so the tab opens on the overview next time.
    private func consumeLink() {
        switch app.careLink { case "task": route = .tasks; case "referral": route = .referrals; case "records": route = .records; default: return }
        app.careLink = nil
    }

    private func consume(_ c: CareSegment) {
        consumeLink()
        switch c {
        case .appointments: route = .appointments; app.care = .records
        default: break
        }
        switch Launch.open {
        case "tasks": route = .tasks
        case "referrals": route = .referrals
        case "vaccinations", "visit", "rx", "rxpdf", "careplan": route = .records
        case "refills": route = .refills
        default: break
        }
    }

    private func load() async {
        guard !app.offline else { return }
        async let a: [Appointment]? = try? await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)
        async let p: CarePlan? = try? await APIClient.shared.get("/api/patients/me/care-plan", as: CarePlan.self)
        // The other four reads do not depend on these two or on each other: start them together.
        async let t: Void = tasks.load()
        async let r: Void = referrals.load()
        async let f: Void = refills.load()
        async let c: Void = caregivers.loadMine()
        appts = (await a) ?? appts; plan = (await p)?.items ?? plan; apptsLoaded = true
        _ = await (t, r, f, c)
    }

    // MARK: Coming up

    @ViewBuilder private var comingUp: some View {
        HomeSection(header: SectionHeader("care2.coming_up")) {
            if !apptsLoaded && !app.offline { NirSkeletonCard(height: 110) }
            else if upcoming.isEmpty {
                NirCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("care2.appt.empty").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                        Button { route = .appointments } label: { Label("care2.appt.book", systemImage: "calendar.badge.plus").frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true))
                    }
                }
            } else {
                ForEach(upcoming.prefix(2)) { a in apptCard(a) }
            }
        }
    }

    private func apptState(_ a: Appointment) -> String {
        if a.isCheckedIn { return L.t("care2.appt.checked_in") }
        if a.displayStatus != nil { return L.t(a.tag.key) }
        return a.confirmation == "pending" ? L.t("care2.appt.pending") : L.t("care2.appt.confirmed")
    }

    private func apptCard(_ a: Appointment) -> some View {
        Button {
            Haptic.selection()
            detail = CareDetail(id: a.id, icon: "calendar", title: a.doctor ?? L.t("appt.title"), lines: ["\(Fmt.weekdayDayMonth(a.startsAt)), \(Fmt.time(a.startsAt))", a.reason.flatMap { plainText($0) } ?? ""].filter { !$0.isEmpty },
                                state: apptState(a), primary: "care2.appt.manage") { route = .appointments }
        } label: {
            HStack(spacing: 14) {
                VStack(spacing: 2) {
                    Text(verbatim: a.startsAt.formatted(.dateTime.day().locale(L.locale))).font(.nir(.mono, size: 22, relativeTo: .title3)).foregroundStyle(NirColor.ink)
                    Text(verbatim: a.startsAt.formatted(.dateTime.month(.abbreviated).locale(L.locale)).uppercased()).font(.ui(11, .uiStrong, relativeTo: .caption2)).foregroundStyle(NirColor.dim)
                }
                .fixedSize().padding(.horizontal, 8).frame(minWidth: 54, minHeight: 58).background(NirColor.mintSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: a.doctor ?? L.t("appt.title")).font(.ui(16, .uiStrong, relativeTo: .callout)).foregroundStyle(NirColor.ink).lineLimit(2)
                    Text(verbatim: "\(Fmt.weekdayDayMonth(a.startsAt)), \(Fmt.time(a.startsAt))").font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                    Text(verbatim: apptState(a)).font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(a.confirmation == "pending" ? NirColor.dim2 : NirColor.accent)
                }
                Spacer(minLength: 0)
                Chevron()
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).nirLayered().contentShape(Rectangle())
        }
        .buttonStyle(.kitPress)
        .accessibilityElement(children: .combine)
    }

    // MARK: To do

    private var todos: [Todo] {
        var out: [Todo] = []
        for t in tasks.items.filter(\.isOpen).sorted(by: { $0.dueAt < $1.dueAt }) {
            out.append(Todo(id: "t-" + t.id, icon: "checklist", title: t.title, state: t.isOverdue ? L.t("care2.task.late") : L.t("care2.task.due", Fmt.dayMonth(t.dueAt)), late: t.isOverdue) {
                detail = CareDetail(id: t.id, icon: "checklist", title: t.title, lines: [t.instructions.flatMap { plainText($0) } ?? "", t.doctor?.name ?? ""].filter { !$0.isEmpty }, state: t.isOverdue ? L.t("care2.task.late") : L.t("care2.task.due", Fmt.dayMonth(t.dueAt)), primary: "care2.task.open") { route = .tasks }
            })
        }
        for r in refills.items where r.isOpen || (r.decidedAt.map { $0 > Date().addingTimeInterval(-14 * 86400) } ?? false) {
            let word = r.status == "requested" ? L.t("care2.refill.requested") : (r.status == "approved" ? L.t("care2.refill.approved") : (r.status == "declined" ? L.t("care2.refill.declined") : r.statusText))
            out.append(Todo(id: "r-" + r.id, icon: "pills", title: L.t("care2.refill.title", r.medicine.name), state: word, late: false) {
                detail = CareDetail(id: r.id, icon: "pills", title: L.t("care2.refill.title", r.medicine.name), lines: [r.doctorNote.flatMap { plainText($0) } ?? ""].filter { !$0.isEmpty }, state: word, primary: "care2.refill.open") { route = .refills }
            })
        }
        for i in plan where i.status != "done" {
            out.append(Todo(id: "p-" + i.id, icon: "list.bullet", title: i.text, state: L.t("care2.plan.from"), late: false) {
                detail = CareDetail(id: i.id, icon: "list.bullet", title: i.text, lines: [], state: L.t("care2.plan.from"), primary: "home.goal.done") {
                    Task { do { try await APIClient.shared.fire("PATCH", "/api/care-items/\(i.id)", body: ["status": "done"]); Haptic.success(); await load() } catch { Haptic.warning(); toasts.say(L.t("dose.toast_failed", i.text)) } }
                }
            })
        }
        return out
    }

    @ViewBuilder private var toDo: some View {
        let items = todos
        HomeSection(header: SectionHeader("care2.todo", action: items.count > 4 ? "care2.see_all" : nil, perform: { route = .tasks })) {
            if !tasks.loaded && !app.offline { NirSkeletonCard(height: 110) }
            else if items.isEmpty {
                NirCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label { Text("care2.todo.empty").font(.ui(16, .uiMedium, relativeTo: .callout)) } icon: { Image(systemName: "checkmark.circle").foregroundStyle(NirColor.accent) }.foregroundStyle(NirColor.ink)
                        Button { app.tab = 3 } label: { Text("care2.todo.ask").frame(maxWidth: .infinity) }.buttonStyle(.kit(.secondary, fullWidth: true))
                    }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.prefix(4).enumerated()), id: \.element.id) { n, t in
                        if n > 0 { KitHairline() }
                        Button { Haptic.selection(); t.open() } label: {
                            HStack(spacing: 12) {
                                Image(systemName: t.icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(NirColor.accent).frame(width: 36, height: 36).background(NirColor.mintSoft, in: Circle()).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: t.title).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(verbatim: t.state).font(.ui(13.5, t.late ? .uiStrong : .ui, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                                }
                                Spacer(minLength: 0)
                                Chevron()
                            }
                            .padding(.vertical, 10).frame(minHeight: 60).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 14).nirLayered()
            }
        }
    }

    // MARK: Care team

    @ViewBuilder private var careTeam: some View {
        let refs = referrals.items.filter { $0.status != "declined" && $0.status != "revoked" }
        let sharing = caregivers.links.filter { $0.status == "active" && !$0.expired }.count
        if !refs.isEmpty || sharing > 0 {
            HomeSection(header: SectionHeader("care2.team")) {
                VStack(spacing: 0) {
                    ForEach(Array(refs.prefix(3).enumerated()), id: \.element.id) { n, r in
                        if n > 0 { KitHairline() }
                        Button { Haptic.selection(); route = .referrals } label: {
                            teamRow(icon: "arrow.triangle.branch", title: r.toLine.isEmpty ? L.t("ref.title") : r.toLine, state: r.canRespond ? L.t("care2.team.waiting") : r.tag.text)
                        }.buttonStyle(.plain)
                    }
                    if sharing > 0 {
                        if !refs.isEmpty { KitHairline() }
                        Button { Haptic.selection(); route = .caregivers } label: { teamRow(icon: "person.2", title: L.t("care2.team.caregivers", sharing), state: L.t("care2.team.manage")) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14).nirLayered()
            }
        }
    }

    private func teamRow(icon: String, title: String, state: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(NirColor.accent).frame(width: 36, height: 36).background(NirColor.mintSoft, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(verbatim: state).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
            }
            Spacer(minLength: 0)
            Chevron()
        }
        .padding(.vertical, 10).frame(minHeight: 60).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

/// The standard bottom sheet for one thing in Care: what it is, where it stands in words, and the one thing to do next.
private struct CareSheet: View {
    let detail: CareDetail
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: detail.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(NirColor.accent).frame(width: 44, height: 44).background(NirColor.mintSoft, in: Circle()).accessibilityHidden(true)
            Text(verbatim: detail.title).font(.display(26, relativeTo: .title2)).tracking(-0.3).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if let s = detail.state { Text(verbatim: s).font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink).padding(.horizontal, 12).frame(minHeight: 28).overlay(Capsule().strokeBorder(NirColor.line, lineWidth: 1)) }
            ForEach(detail.lines, id: \.self) { l in Text(verbatim: l).font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
            Button { done(); detail.action() } label: { Text(detail.primary).frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("care-sheet-primary")
        }
        .padding(.horizontal, KitLayout.gutter).padding(.top, 28).padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nirSheetFit()
    }
}
