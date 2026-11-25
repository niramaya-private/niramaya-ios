import SwiftUI

struct MedicinesView: View {
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var showAdd = false
    @State private var openMed: Medication?

    private var active: [Medication] { doses.meds.filter { $0.status == "active" } }
    private enum Part: Int, CaseIterable { case morning, afternoon, night
        var key: LocalizedStringKey { switch self { case .morning: "meds.morning"; case .afternoon: "meds.afternoon"; case .night: "meds.night" } }
    }
    private func part(_ d: Dose) -> Part {
        let h = Calendar.current.component(.hour, from: d.scheduledAt)
        return h < 12 ? .morning : (h < 17 ? .afternoon : .night)
    }
    private var yesterdayMissed: [Dose] { doses.week.dropLast().last?.doses.filter { $0.status == "missed" } ?? [] }

    var body: some View {
        ScreenScroll(spacing: KitLayout.sectionGap) {
            KitPageTitle("meds.title", meta: L.t("meds.count", active.count))
                .padding(.top, KitLayout.titleTop)
                .riseIn(index: 0)

            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await doses.load(offline: app.offline) } } }
                weekStrip
            }
            .riseIn(index: 1)

            if doses.today.isEmpty && doses.loaded {
                KitPanel { EmptyState(title: "meds.empty") { Button("meds.add") { showAdd = true }.buttonStyle(.kitPrimary) } }
            }
            ForEach(Part.allCases, id: \.rawValue) { p in
                let rows = doses.today.filter { part($0) == p }
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: KitLayout.headGap) {
                        KitSectionHead(p.key)
                        RowGroup { ForEach(rows) { d in doseRow(d) } }
                    }
                }
            }
            if !yesterdayMissed.isEmpty {
                VStack(alignment: .leading, spacing: KitLayout.headGap) {
                    KitSectionHead("meds.yesterday")
                    RowGroup { ForEach(yesterdayMissed) { d in doseRow(d) } }
                }
            }
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if doses.today.contains(where: { doses.status($0) == "missed" }) || !yesterdayMissed.isEmpty {
                    Notice("meds.missed_help", severity: .info)
                }
                ForEach(active.filter { endsSoon($0) }) { m in
                    Notice(verbatim: L.t("meds.refill", m.name), severity: .info)
                }
                Button { showAdd = true } label: { Label("meds.add", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.secondary, fullWidth: true))
            }
        }
        .navigationTitle("tab.medicines")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) } }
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

    // MARK: week strip

    private var weekStrip: some View {
        KitPanel {
            VStack(alignment: .leading, spacing: 14) {
                KitPanelTitle("meds.this_week")
                HStack(spacing: 6) {
                    ForEach(doses.week) { day in
                        VStack(spacing: 8) {
                            Text(day.day.formatted(.dateTime.weekday(.abbreviated).locale(L.locale))).font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2).lineLimit(1).minimumScaleFactor(0.7)
                            DayDot(kind: DayDot.Kind(dayKey(day)))
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: day.day.formatted(.dateTime.weekday(.wide).locale(L.locale))))
                        .accessibilityValue(Text(LocalizedStringKey(dayKey(day))))
                    }
                }
                if doses.week.isEmpty { Text("meds.week_none").font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
            }
        }
    }

    private func dayKey(_ d: DayDoses) -> String {
        if Calendar.current.isDateInToday(d.day) { return "meds.day.today" }
        if d.doses.isEmpty { return "meds.day.none" }
        let t = d.doses.filter { $0.status == "taken" }.count
        return t == d.doses.count ? "meds.day.all" : (t > 0 ? "meds.day.some" : "meds.day.missed")
    }

    // MARK: rows

    private func doseRow(_ d: Dose) -> some View {
        let st = doses.status(d)
        let med = doses.meds.first { $0.id == d.medicationId }
        return HStack(spacing: 6) {
            Button {
                if st == "pending" || st == "missed" { withAnimation(NirMotion.standard(reduceMotion: reduce)) { doses.markTaken(d, toasts: toasts) } }
            } label: { tick(st).frame(width: 44, height: 44) }
            .buttonStyle(.plain).accessibilityLabel(Text(L.t("dose.mark_taken_named", d.name))).accessibilityAddTraits(st == "taken" ? .isSelected : [])
            .accessibilityIdentifier("take-\(d.name)")
            Button { openMed = med } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(d.name) \(d.doseText)").font(.figure(15.5, relativeTo: .body)).foregroundStyle(st == "taken" ? NirColor.dim2 : NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: med?.instructions ?? Fmt.time(d.scheduledAt)).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    doseChip(d, st)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.vertical, 6).frame(minHeight: 56)
    }

    @ViewBuilder private func tick(_ st: String) -> some View {
        ZStack {
            switch st {
            case "taken":
                Circle().fill(NirColor.green).frame(width: 30, height: 30)
                Circle().strokeBorder(NirColor.ink, lineWidth: 1).frame(width: 30, height: 30)
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(NirColor.onField)
            case "missed": Circle().strokeBorder(NirColor.dim2, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 30, height: 30)
            case "skipped":
                Circle().strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 30, height: 30)
                Image(systemName: "minus").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.dim)
            default: Circle().strokeBorder(NirColor.ink, lineWidth: 1.5).frame(width: 30, height: 30)
            }
        }
    }

    @ViewBuilder private func doseChip(_ d: Dose, _ st: String) -> some View {
        switch st {
        case "taken": SeverityChip(severity: .fine, text: "dose.taken")
        case "missed": SeverityChip(severity: .notChecked, text: "dose.missed")
        case "skipped": StateChip(.unknown, "dose.skipped")
        default:
            if doses.due(d) <= Date().addingTimeInterval(3600) { Text(L.t("dose.due_at", Fmt.time(doses.due(d)))).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.ink) }
            else { Text("dose.later").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
        }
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
                            .accessibilityLabel(Text(verbatim: d.formatted(.dateTime.weekday(.wide).locale(L.locale)))).accessibilityValue(Text(LocalizedStringKey("meds.day.\(k)")))
                        }
                    }
                }
            }
            VStack(spacing: KitLayout.stackGap) {
                Button {
                    app.askPrefill = L.t("meds.ask_q", med.name); app.tab = 2; dismiss()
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
