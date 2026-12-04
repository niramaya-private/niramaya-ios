import SwiftUI

struct MedicinesView: View {
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var showAdd = false
    @State private var openMed: Medication?

    private var active: [Medication] { doses.meds.filter { $0.status == "active" } }
    private var yesterdayMissed: [Dose] { doses.week.dropLast().last?.doses.filter { $0.status == "missed" } ?? [] }
    private var refills: [Medication] { active.filter { endsSoon($0) } }
    private var missedToday: Int { doses.today.filter { doses.status($0) == "missed" }.count }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("meds.title", meta: L.t("meds.count", active.count))
                .riseIn(index: 0)

            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await doses.load(offline: app.offline) } } }
                summary
            }
            .riseIn(index: 1)

            schedule.riseIn(index: 2)
            if missedToday > 0 || !yesterdayMissed.isEmpty || !refills.isEmpty { attention.riseIn(index: 3) }
            allMedicines.riseIn(index: 4)

            Button { showAdd = true } label: { Label("meds.add", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityIdentifier("add-medicine")
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openMed) { MedicineDetailView(med: $0) }
        .sheet(isPresented: $showAdd) { AddEntrySheet(kind: .medicine) { await doses.load(offline: app.offline) } }
        .task {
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

    // MARK: summary: the ring for today and the heat strip for the week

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
                            Text(verbatim: "\(doses.takenCount)/\(doses.today.count)").font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("meds.today_progress").font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink)
                            Text(verbatim: weekRatio.map { L.t("meds.week_ratio", $0) } ?? L.t("meds.week_none")).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    KitHairline()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("meds.this_week").font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        heatStrip
                    }
                }
            }
        }
    }

    private func fraction(_ d: DayDoses) -> Double? {
        let all = d.doses
        guard !all.isEmpty else { return nil }
        return Double(all.filter { $0.status == "taken" }.count) / Double(all.count)
    }

    /// Seven squares, one per day. Mint fills as more doses were taken; a dashed outline is a day with no doses on file.
    private var heatStrip: some View {
        HStack(spacing: 6) {
            ForEach(doses.week) { day in
                let f = fraction(day)
                let today = Calendar.current.isDateInToday(day.day)
                VStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(f.map { NirColor.mint.opacity(0.18 + 0.82 * $0) } ?? Color.clear)
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(f == nil ? NirColor.line : (today ? NirColor.pine : Color.clear), style: StrokeStyle(lineWidth: today ? 2 : 1, dash: f == nil ? [3, 3] : []))
                        Text(verbatim: f == nil ? "\u{2013}" : "\(day.doses.filter { $0.status == "taken" }.count)/\(day.doses.count)").font(.figure(12, relativeTo: .caption)).foregroundStyle(f == nil ? NirColor.dim : NirColor.onField).minimumScaleFactor(0.7).lineLimit(1)
                    }
                    .frame(height: 40)
                    Text(day.day.formatted(.dateTime.weekday(.abbreviated).locale(L.locale))).font(.ui(12, relativeTo: .caption)).foregroundStyle(today ? NirColor.ink : NirColor.dim2).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: day.day.formatted(.dateTime.weekday(.wide).locale(L.locale))))
                .accessibilityValue(Text(verbatim: f.map { L.t("meds.day.pct", Int(($0 * 100).rounded())) } ?? L.t("meds.day.none")))
            }
        }
    }

    // MARK: schedule by time of day

    private func mark(_ d: Dose) -> DoseMark {
        switch doses.status(d) { case "taken": .taken; case "missed": .overdue; case "skipped": .skipped; default: .pending }
    }

    @ViewBuilder private var schedule: some View {
        HomeSection(header: SectionHeader("meds.schedule")) {
            if !doses.loaded {
                SkeletonList()
            } else if doses.today.isEmpty {
                EmptyCard(title: "meds.empty") { Button("meds.add") { showAdd = true }.buttonStyle(.kitPrimary) }
            } else {
                NirCard {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(DayPart.allCases) { part in
                            let rows = doses.today.filter { DayPart.of($0.scheduledAt) == part }
                            if !rows.isEmpty {
                                VStack(alignment: .leading, spacing: 0) {
                                    DayPartLabel(part: part).padding(.bottom, 2)
                                    ForEach(rows) { d in
                                        let med = doses.meds.first { $0.id == d.medicationId }
                                        TimelineRow(mark: mark(d), title: "\(d.name) \(d.doseText)", time: Fmt.time(d.scheduledAt), subtitle: med?.instructions,
                                                    onToggle: { withAnimation(reduce ? nil : .smooth(duration: 0.25)) { doses.markTaken(d, toasts: toasts) } },
                                                    onOpen: med == nil ? nil : { openMed = med })
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: needs attention

    private var attention: some View {
        HomeSection(header: SectionHeader("meds.attention")) {
            NirCard {
                VStack(alignment: .leading, spacing: 0) {
                    RowGroupLess {
                        ForEach(yesterdayMissed) { d in
                            ListRow(icon: "clock.arrow.circlepath", title: Text(verbatim: "\(d.name) \(d.doseText)"), subtitle: Text("meds.missed_yesterday")) { StateChip(.unknown, "dose.missed") }
                        }
                        ForEach(refills) { m in
                            ListRow(icon: "arrow.triangle.2.circlepath", title: Text(verbatim: m.name), subtitle: Text(verbatim: L.t("meds.refill", m.name))) { EmptyView() }
                        }
                        if missedToday > 0 || !yesterdayMissed.isEmpty {
                            ListRow(icon: "info.circle", title: Text("meds.missed_title"), subtitle: Text("meds.missed_help")) { EmptyView() }
                        }
                    }
                }
            }
        }
    }

    // MARK: all medicines

    @ViewBuilder private var allMedicines: some View {
        HomeSection(header: SectionHeader("meds.all", caption: active.isEmpty ? nil : "\(active.count)")) {
            if active.isEmpty && doses.loaded { EmptyCard("meds.none_active") }
            else if !active.isEmpty {
                NirCard {
                    RowGroupLess {
                        ForEach(active) { m in
                            Button { openMed = m } label: {
                                HStack(spacing: 12) {
                                    IconDisc(symbol: "pills")
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(verbatim: "\(m.name) \(m.doseText)").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                                        Text(verbatim: m.times.joined(separator: "  ")).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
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
}

/// Rows with a hairline between them, inside a card that already has its padding.
struct RowGroupLess<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { VStack(spacing: 0) { _VariadicView.Tree(RowDivider()) { content } } }
}

private struct RowDivider: _VariadicView_UnaryViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        let last = children.last?.id
        VStack(spacing: 0) { ForEach(children) { c in c; if c.id != last { KitHairline() } } }
    }
}

/// One day of the week strip: all taken (green), some (half), missed (dashed), today (ring), none (dotted).
struct DayDot: View {
    enum Kind {
        case all, some, missed, today, none
        init(_ key: String) {
            switch key { case "meds.day.all": self = .all; case "meds.day.some": self = .some; case "meds.day.missed": self = .missed; case "meds.day.today": self = .today; default: self = .none }
        }
    }
    let kind: Kind

    var body: some View {
        ZStack {
            switch kind {
            case .all:
                Circle().fill(NirColor.green); Circle().strokeBorder(NirColor.ink, lineWidth: 1)
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(NirColor.onField)
            case .some:
                Circle().strokeBorder(NirColor.ink, lineWidth: 1.5)
                Image(systemName: "minus").font(.system(size: 12, weight: .bold)).foregroundStyle(NirColor.ink)
            case .missed:
                Circle().strokeBorder(NirColor.dim2, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.dim2)
            case .today: Circle().strokeBorder(NirColor.ink, lineWidth: 2.5)
            case .none: Circle().strokeBorder(NirColor.dim.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
            }
        }.frame(width: 30, height: 30)
    }
}

// MARK: detail

struct MedicineDetailView: View {
    let med: Medication
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(\.dismiss) private var dismiss
    @State private var confirmStop = false
    @State private var error: String?
    @State private var engine = NirmayaMascotEngine()

    private var history: [(Date, String)] {
        doses.week.map { day in
            let m = day.doses.filter { $0.medicationId == med.id }
            let key = Calendar.current.isDateInToday(day.day) ? "today" : (m.isEmpty ? "none" : (m.allSatisfy { $0.status == "taken" } ? "all" : (m.contains { $0.status == "taken" } ? "some" : "missed")))
            return (day.day, key)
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
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                panel("meds.for") {
                    StateChip(.unknown, "meds.not_on_file")
                    Text("meds.for.note").font(.ui(14.5)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                }
                panel("meds.how_to_take") {
                    Text(verbatim: med.instructions ?? L.t("meds.no_instructions")).font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    if med.instructions == nil { StateChip(.unknown, "meds.not_on_file") }
                    Text(verbatim: med.times.joined(separator: "  ")).font(.figure(17)).foregroundStyle(NirColor.ink)
                }
                panel("meds.how_long") {
                    Text(verbatim: L.t("meds.since", med.startDate ?? "")).font(.ui(15)).foregroundStyle(NirColor.ink)
                }
                panel("meds.side_effects") {
                    StateChip(.unknown, "meds.not_on_file")
                    Text("meds.side_effects.note").font(.ui(14.5)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                }
                panel("meds.last7") {
                    HStack(spacing: 6) {
                        ForEach(history, id: \.0) { (d, k) in
                            VStack(spacing: 6) {
                                Text(d.formatted(.dateTime.weekday(.narrow).locale(L.locale))).font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                                DayDot(kind: DayDot.Kind("meds.day.\(k)"))
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: d.formatted(.dateTime.weekday(.wide).locale(L.locale)))).accessibilityValue(Text(LocalizedStringKey("meds.day." + k)))
                        }
                    }
                }
            }
            VStack(spacing: KitLayout.stackGap) {
                Button {
                    dismiss(); app.ask(L.t("meds.ask_q", med.name))
                } label: {
                    HStack(spacing: 10) {
                        NirmayaMascotView(size: 26, engine: engine) { OrbSignal() }.frame(width: 30, height: 30)
                        Text(L.t("meds.ask_about", med.name))
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(.kit(.primary, fullWidth: true))
                if med.status == "active" {
                    Button(role: .destructive) { confirmStop = true } label: { Text("meds.stop").frame(maxWidth: .infinity) }.buttonStyle(.kit(.destructive, fullWidth: true))
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(Text("meds.stop.confirm"), isPresented: $confirmStop, titleVisibility: .visible) {
            Button("meds.stop", role: .destructive) { Task { await stop() } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("meds.stop.note") }
    }

    private func panel<C: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> C) -> some View {
        KitPanel {
            VStack(alignment: .leading, spacing: 10) {
                KitPanelTitle(title)
                content()
            }
        }
    }

    private func stop() async {
        do { try await APIClient.shared.fire("POST", "/api/patients/me/medications/\(med.id)/stop", body: Optional<Empty>.none); Haptic.success(); await doses.load(offline: false); dismiss() }
        catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }
}
