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
        ScreenScroll(spacing: Space.l) {
            PageHeader("meds.title", subtitle: nil)
            Text(L.t("meds.count", active.count)).font(.bodyUI).foregroundStyle(Color.muted).padding(.top, -Space.m)
            if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? Date()))) }
            if let e = doses.error { Notice(verbatim: e, severity: .check) { Task { await doses.load(offline: app.offline) } } }
            weekStrip
            if doses.today.isEmpty && doses.loaded {
                Card { EmptyState(icon: "pills", title: "meds.empty", actionTitle: "meds.add", action: { showAdd = true }) }
            }
            ForEach(Part.allCases, id: \.rawValue) { p in
                let rows = doses.today.filter { part($0) == p }
                if !rows.isEmpty {
                    SectionLabel(p.key)
                    RowGroup { ForEach(rows) { d in doseRow(d) } }
                }
            }
            if !yesterdayMissed.isEmpty {
                SectionLabel("meds.yesterday")
                RowGroup { ForEach(yesterdayMissed) { d in doseRow(d, past: true) } }
            }
            if doses.today.contains(where: { doses.status($0) == "missed" }) || !yesterdayMissed.isEmpty {
                Notice("meds.missed_help", severity: .check)
            }
            ForEach(active.filter { endsSoon($0) }) { m in
                Notice(verbatim: L.t("meds.refill", m.name), severity: .info)
            }
            Button { showAdd = true } label: { Label("meds.add", systemImage: "plus") }.buttonStyle(.secondary)
        }
        .navigationBarHidden(true)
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
        Card(title: "meds.this_week") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: Space.m) {
                ForEach(doses.week) { day in
                    VStack(spacing: 6) {
                        Text(day.day.formatted(.dateTime.weekday(.abbreviated).locale(L.locale))).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
                        dayDot(day)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: day.day.formatted(.dateTime.weekday(.wide).locale(L.locale))))
                    .accessibilityValue(Text(LocalizedStringKey(dayKey(day))))
                }
            }
            if doses.week.isEmpty { Text("meds.week_none").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
        }
    }

    private func dayKey(_ d: DayDoses) -> String {
        if Calendar.current.isDateInToday(d.day) { return "meds.day.today" }
        if d.doses.isEmpty { return "meds.day.none" }
        let t = d.doses.filter { $0.status == "taken" }.count
        return t == d.doses.count ? "meds.day.all" : (t > 0 ? "meds.day.some" : "meds.day.missed")
    }

    @ViewBuilder private func dayDot(_ d: DayDoses) -> some View {
        let k = dayKey(d)
        ZStack {
            switch k {
            case "meds.day.all": Circle().fill(Color.accent); Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.onAccent)
            case "meds.day.some": Circle().strokeBorder(Color.accent, lineWidth: 2); Image(systemName: "minus").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.accentText)
            case "meds.day.missed": Circle().strokeBorder(Color.check, style: StrokeStyle(lineWidth: 2, dash: [3, 3])); Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.check)
            case "meds.day.today": Circle().strokeBorder(Color.ink, lineWidth: 2)
            default: Circle().strokeBorder(Color.unknown.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
            }
        }.frame(width: 30, height: 30)
    }

    // MARK: rows

    private func doseRow(_ d: Dose, past: Bool = false) -> some View {
        let st = doses.status(d)
        let med = doses.meds.first { $0.id == d.medicationId }
        return HStack(spacing: Space.s) {
            Button {
                if st == "pending" || st == "missed" { withAnimation(reduce ? Motion.quick : Motion.settle) { doses.markTaken(d, toasts: toasts) } }
            } label: { tick(st).frame(width: Space.target, height: Space.target) }
            .buttonStyle(.plain).accessibilityLabel(Text(L.t("dose.mark_taken_named", d.name))).accessibilityAddTraits(st == "taken" ? .isSelected : [])
            .accessibilityIdentifier("take-\(d.name)")
            Button { openMed = med } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(d.name) \(d.doseText)").font(.data(16, .medium, relativeTo: .body)).foregroundStyle(st == "taken" ? Color.muted : Color.ink).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: med?.instructions ?? Fmt.time(d.scheduledAt)).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: Space.xs)
                    doseChip(d, st)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.s).frame(minHeight: Space.rowMin)
        .background(st == "missed" ? Color.checkBg.opacity(0.5) : Color.clear)
    }

    @ViewBuilder private func tick(_ st: String) -> some View {
        ZStack {
            switch st {
            case "taken": Circle().fill(Color.accent).frame(width: 30, height: 30).transition(.scale); Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.onAccent)
            case "missed": Circle().strokeBorder(Color.check, style: StrokeStyle(lineWidth: 2, dash: [3, 3])).frame(width: 30, height: 30)
            case "skipped": Circle().strokeBorder(Color.unknown, style: StrokeStyle(lineWidth: 2, dash: [3, 3])).frame(width: 30, height: 30); Image(systemName: "minus").font(.system(size: 12)).foregroundStyle(Color.unknown)
            default: Circle().strokeBorder(Color.muted, lineWidth: 2).frame(width: 30, height: 30)
            }
        }
    }

    @ViewBuilder private func doseChip(_ d: Dose, _ st: String) -> some View {
        switch st {
        case "taken": Chip(text: Text("dose.taken"), icon: "checkmark", fg: .fine, bg: .fineBg)
        case "missed": Chip(text: Text("dose.missed"), icon: "exclamationmark.triangle.fill", fg: .check, bg: .checkBg)
        case "skipped": StateChip(.unknown, "dose.skipped")
        default:
            if doses.due(d) <= Date().addingTimeInterval(3600) { Chip(text: Text(L.t("dose.due_at", Fmt.time(doses.due(d)))), fg: .accentText) }
            else { Chip(text: Text("dose.later"), fg: .muted) }
        }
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

    private var history: [(Date, String)] {
        doses.week.map { day in
            let m = day.doses.filter { $0.medicationId == med.id }
            let key = Calendar.current.isDateInToday(day.day) ? "today" : (m.isEmpty ? "none" : (m.allSatisfy { $0.status == "taken" } ? "all" : (m.contains { $0.status == "taken" } ? "some" : "missed")))
            return (day.day, key)
        }
    }

    var body: some View {
        ScreenScroll(spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(verbatim: med.name).font(.screenTitle).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Text(verbatim: med.doseText).font(.data(20, .medium, relativeTo: .title3)).foregroundStyle(Color.ink)
                if med.source == "doctor" { StateChip(.confirmed, "meds.prescribed") } else { StateChip(.draft, "meds.you_added") }
            }
            if let error { Notice(verbatim: error, severity: .check) }
            Card(title: "meds.for") {
                StateChip(.unknown, "meds.not_on_file")
                Text("meds.for.note").font(.bodyUI).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            Card(title: "meds.how_to_take") {
                Text(verbatim: med.instructions ?? L.t("meds.no_instructions")).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                if med.instructions == nil { StateChip(.unknown, "meds.not_on_file") }
                Text(verbatim: med.times.joined(separator: "  ")).font(.data(17, .medium)).foregroundStyle(Color.ink)
            }
            Card(title: "meds.how_long") {
                Text(verbatim: L.t("meds.since", med.startDate ?? "")).font(.bodyUI).foregroundStyle(Color.ink)
            }
            Card(title: "meds.side_effects") {
                StateChip(.unknown, "meds.not_on_file")
                Text("meds.side_effects.note").font(.bodyUI).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }
            Card(title: "meds.last7") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 6)], spacing: Space.s) {
                    ForEach(history, id: \.0) { (d, k) in
                        VStack(spacing: 4) {
                            Text(d.formatted(.dateTime.weekday(.narrow).locale(L.locale))).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
                            Image(systemName: k == "all" ? "checkmark.circle.fill" : (k == "some" ? "minus.circle" : (k == "missed" ? "xmark.circle" : (k == "today" ? "circle" : "circle.dashed"))))
                                .font(.system(size: 24)).foregroundStyle(k == "all" ? Color.accent : (k == "missed" ? Color.check : (k == "none" ? Color.unknown : Color.muted)))
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: d.formatted(.dateTime.weekday(.wide).locale(L.locale)))).accessibilityValue(Text(LocalizedStringKey("meds.day.\(k)")))
                    }
                }
            }
            Button {
                app.askPrefill = L.t("meds.ask_q", med.name); app.tab = 2; dismiss()
            } label: {
                HStack(spacing: Space.s) { NirmayaView(state: .idle, size: 32); Text(L.t("meds.ask_about", med.name)) }
            }.buttonStyle(.primary)
            if med.status == "active" {
                Button(role: .destructive) { confirmStop = true } label: { Text("meds.stop") }.buttonStyle(SecondaryButtonStyle(tint: .stop))
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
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
