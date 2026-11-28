import SwiftUI

struct MedicinesView: View {
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var showAdd = false
    @State private var openMed: Medication?
    @State private var showRefills = Launch.open == "refills"
    @State private var refillOpen = 0

    private var active: [Medication] { doses.meds.filter { $0.status == "active" } }
    private var yesterdayMissed: [Dose] { doses.week.dropLast().last?.doses.filter { $0.status == "missed" } ?? [] }
    private var refills: [Medication] { active.filter { endsSoon($0) } }
    private var missedToday: Int { doses.today.filter { doses.status($0) == "missed" }.count }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("meds.title", meta: doses.loaded ? L.plural("meds.count", active.count) : nil)

            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await doses.load(offline: app.offline) } } }
                summary
            }

            schedule
            if missedToday > 0 || !yesterdayMissed.isEmpty || !refills.isEmpty { attention }
            allMedicines
            NirGroup {
                Button { showRefills = true } label: {
                    ListRow(icon: "arrow.triangle.2.circlepath", title: Text("refill.title"), subtitle: refillOpen > 0 ? Text(verbatim: L.plural("refill.open_count", refillOpen)) : nil)
                }.buttonStyle(.plain).accessibilityIdentifier("open-refills")
            }

            Button { showAdd = true } label: { Label("meds.add", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityIdentifier("add-medicine")
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openMed) { MedicineDetailView(med: $0) }
        .navigationDestination(isPresented: $showRefills) { RefillsView() }
        .sheet(isPresented: $showAdd) { AddEntrySheet(kind: .medicine) { await doses.load(offline: app.offline) } }
        .task {
            if !app.offline { let r = RefillsVM(); await r.load(); refillOpen = r.openCount }
            if !doses.loaded { await doses.load(offline: app.offline) }
            if Launch.open == "medicine" { openMed = active.first }
        }
        .refreshable { await doses.load(offline: app.offline) }
    }

    private func endsSoon(_ m: Medication) -> Bool {
        guard let e = m.endDate else { return false }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = Config.tz; f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: e) else { return false }
        let days = d.timeIntervalSinceNow / 86400
        return days >= 0 && days <= 7
    }

    // MARK: summary: today's ring and the week as figures

    private var weekRatio: Int? {
        let past = doses.week.filter { !Calendar.current.isDateInToday($0.day) }.flatMap(\.doses)
        guard !past.isEmpty else { return nil }
        return Int((Double(past.filter { $0.status == "taken" }.count) / Double(past.count) * 100).rounded())
    }

    @ViewBuilder private var summary: some View {
        if !doses.loaded {
            NirCard { VStack(alignment: .leading, spacing: 12) { Skeleton(width: 160, height: 18); Skeleton(height: 44) } }
        } else {
            NirCard {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 16) {
                        ProgressRing(progress: Double(doses.takenCount) / Double(max(1, doses.today.count)), size: 64, lineWidth: 8) {
                            Text(verbatim: doses.today.isEmpty ? "\u{2013}" : "\(doses.takenCount)/\(doses.today.count)").font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("meds.today_progress").font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink)
                            Text(verbatim: weekRatio.map { L.t("meds.week_ratio", $0) } ?? L.t("meds.week_none")).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    KitHairline()
                    FigureStrip(cells: doses.week.map { day in
                        let taken = day.doses.filter { $0.status == "taken" }.count
                        return .init(id: day.day, value: day.doses.isEmpty ? nil : "\(taken)/\(day.doses.count)",
                                     label: day.day.formatted(.dateTime.weekday(.abbreviated).locale(L.locale)), today: Calendar.current.isDateInToday(day.day),
                                     a11y: day.day.formatted(.dateTime.weekday(.wide).locale(L.locale)))
                    })
                }
            }
        }
    }

    // MARK: schedule by time of day

    private func mark(_ d: Dose) -> DoseMark {
        switch doses.status(d) { case "taken": .taken; case "missed": .overdue; case "skipped": .skipped; default: .pending }
    }

    @ViewBuilder private var schedule: some View {
        if !doses.loaded {
            HomeSection(header: SectionHeader("meds.schedule")) { SkeletonList() }
        } else if doses.today.isEmpty {
            HomeSection(header: SectionHeader("meds.schedule")) {
                NirGroup { EmptyState(title: "meds.empty", message: nil, symbol: nil) { Button("meds.add") { showAdd = true }.buttonStyle(.kitPrimary) }.padding(.vertical, 8) }
            }
        } else {
            VStack(alignment: .leading, spacing: HomeLayout.inner) {
                SectionHeader("meds.schedule", caption: missedToday > 0 ? L.t("today.not_taken", missedToday) : nil)
                ForEach(DayPart.allCases) { part in
                    let rows = doses.today.filter { DayPart.of($0.scheduledAt) == part }
                    if !rows.isEmpty {
                        NirGroup(header: part.key) {
                            ForEach(rows) { d in
                                let med = doses.meds.first { $0.id == d.medicationId }
                                TimelineRow(mark: mark(d), title: "\(d.name) \(d.doseText)", time: Fmt.time(d.scheduledAt), subtitle: med?.instructions,
                                            onToggle: { withAnimation(reduce ? nil : .smooth(duration: 0.2)) { doses.markTaken(d, toasts: toasts) } },
                                            onOpen: med == nil ? nil : { openMed = med })
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: needs attention

    private var attention: some View {
        NirGroup(header: "meds.attention") {
            ForEach(yesterdayMissed) { d in
                ListRow(icon: "clock.arrow.circlepath", title: Text(verbatim: "\(d.name) \(d.doseText)"), subtitle: Text("meds.missed_yesterday")) { EmptyView() }
            }
            ForEach(refills) { m in
                ListRow(icon: "arrow.triangle.2.circlepath", title: Text(verbatim: m.name), subtitle: Text(verbatim: L.t("meds.refill", m.name))) { EmptyView() }
            }
        }
    }

    // MARK: all medicines

    @ViewBuilder private var allMedicines: some View {
        HomeSection(header: SectionHeader("meds.all", caption: active.isEmpty ? nil : "\(active.count)")) {
            if active.isEmpty && doses.loaded { NirGroup { EmptyState("meds.none_active").padding(.vertical, 8) } }
            else if !active.isEmpty {
                NirGroup {
                    ForEach(active) { m in
                        Button { openMed = m } label: {
                            HStack(spacing: 12) {
                                IconDisc(symbol: "pills")
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: "\(m.name) \(m.doseText)").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                                    if !m.times.isEmpty { Text(verbatim: m.times.joined(separator: "  ")).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                                    if m.source == "doctor" { StateChip(.confirmed, "meds.prescribed") } else { StateChip(.draft, "meds.you_added") }
                                }
                                Spacer(minLength: 4)
                                Chevron()
                            }
                            .padding(.vertical, 10).frame(minHeight: 56).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: detail

struct MedicineDetailView: View {
    let med: Medication
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(BadgeStore.self) private var badges
    @Environment(\.dismiss) private var dismiss
    @State private var confirmStop = false
    @State private var error: String?
    @State private var requestRefill = false

    /// This medicine over the last seven days: taken of due, a dash for a day with nothing due.
    private var week: [FigureStrip.Cell] {
        doses.week.map { day in
            let m = day.doses.filter { $0.medicationId == med.id }
            let taken = m.filter { $0.status == "taken" }.count
            return .init(id: day.day, value: m.isEmpty ? nil : "\(taken)/\(m.count)", label: day.day.formatted(.dateTime.weekday(.abbreviated).locale(L.locale)),
                         today: Calendar.current.isDateInToday(day.day), a11y: day.day.formatted(.dateTime.weekday(.wide).locale(L.locale)))
        }
    }

    var body: some View {
        ScreenScroll(spacing: KitLayout.sectionGap) {
            VStack(alignment: .leading, spacing: 10) {
                KitPageTitle(verbatim: med.name, meta: med.doseText)
                if med.source == "doctor" { StateChip(.confirmed, "meds.prescribed") } else { StateChip(.draft, "meds.you_added") }
            }
            .padding(.top, KitLayout.titleTop)
            if let error { Notice(verbatim: error, severity: .info) }
            NirGroup {
                FactRow(label: "meds.dose", value: med.doseText)
                FactRow(label: "meds.how_to_take", value: med.instructions)
                FactRow(label: "meds.schedule", value: med.times.isEmpty ? nil : med.times.joined(separator: ", "), mono: true)
                FactRow(label: "meds.since_label", value: Fmt.isoDay(med.startDate))
                if med.endDate != nil { FactRow(label: "meds.until_label", value: Fmt.isoDay(med.endDate)) }
            }
            NirGroup(header: "meds.last7") { FigureStrip(cells: week).padding(.vertical, 14) }
            VStack(spacing: KitLayout.stackGap) {
                Button {
                    dismiss(); app.ask(L.t("meds.ask_q", med.name))
                } label: { Label(L.t("meds.ask_about", med.name), systemImage: "sparkles").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.secondary, fullWidth: true))
                if med.status == "active" {
                    Button { requestRefill = true } label: { Label("refill.request", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity) }
                        .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityIdentifier("request-refill")
                    Button(role: .destructive) { confirmStop = true } label: { Text("meds.stop").frame(maxWidth: .infinity) }.buttonStyle(.kit(.destructive, fullWidth: true))
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $requestRefill) { RefillRequestSheet(med: med) { Task { await badges.refresh() } } }
        .confirmationDialog(Text("meds.stop.confirm"), isPresented: $confirmStop, titleVisibility: .visible) {
            Button("meds.stop", role: .destructive) { Task { await stop() } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("meds.stop.note") }
    }

    private func stop() async {
        do { try await APIClient.shared.fire("POST", "/api/patients/me/medications/\(med.id)/stop", body: Optional<Empty>.none); Haptic.success(); await doses.load(offline: false); dismiss() }
        catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }
}
