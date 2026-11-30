import SwiftUI

/// Medicines, sorted by what matters now: Due now (one big tap to mark taken or skip), Later today, Taken (folded), then All medicines.
/// No more than three facts on a row. A medicine opens in the shared bottom sheet.
struct MedicinesView: View {
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var size
    @State private var showAdd = false
    @State private var openMed: Medication?
    @State private var doseSheet: Dose?
    @State private var confirming: Set<String> = []
    @State private var showTaken = false
    @State private var showRefills = Launch.open == "refills"
    @State private var refillOpen = 0

    private var active: [Medication] { doses.meds.filter { $0.status == "active" } }
    private func open(_ d: Dose) -> Bool { let s = doses.status(d); return s == "pending" || s == "missed" }
    /// Missed earlier today: the server says missed. Not a big card; a folded group with one tap to skip them all.
    private var missed: [Dose] { doses.today.filter { doses.status($0) == "missed" }.sorted { $0.scheduledAt < $1.scheduledAt } }
    /// Due now: still pending and due within the next hour, at most three big cards (the soonest).
    private var dueNow: [Dose] { Array(doses.today.filter { doses.status($0) == "pending" && doses.due($0) <= Date().addingTimeInterval(3600) }.sorted { doses.due($0) < doses.due($1) }.prefix(3)) }
    /// Everything still to do that is not a big card and not missed.
    private var later: [Dose] { doses.today.filter { d in doses.status(d) == "pending" && !dueNow.contains { $0.id == d.id } }.sorted { $0.scheduledAt < $1.scheduledAt } }
    private var done: [Dose] { doses.today.filter { let s = doses.status($0); return s == "taken" || s == "skipped" }.sorted { $0.scheduledAt < $1.scheduledAt } }
    private func nextTime(_ m: Medication) -> String? {
        if let d = doses.today.filter({ $0.medicationId == m.id && doses.status($0) != "taken" && doses.status($0) != "skipped" }).min(by: { $0.scheduledAt < $1.scheduledAt }) { return Fmt.time(d.scheduledAt) }
        return m.times.first
    }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("meds.title", subtitle: "meds.sub", icon: "pills", chips: doses.loaded ? [PageChip(text: L.plural("meds.count", active.count), icon: "pills")] : [])
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                if app.offline { Notice(verbatim: L.t("offline.notice", Fmt.time(doses.cachedAt ?? Date()))) }
                if let e = doses.error { Notice(verbatim: e, severity: .info) { Task { await doses.load(offline: app.offline) } } }
            }
            if !doses.loaded { NirSkeletonCard(height: 170) }
            else if doses.today.isEmpty { emptyDay }
            else {
                dueSection
                if !missed.isEmpty { missedSection }
                if !later.isEmpty { laterSection }
                if !done.isEmpty { doneSection }
            }
            allMedicines
            Button { showAdd = true } label: { Label("meds.add", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityIdentifier("add-medicine")
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showRefills) { RefillsView() }
        .nirSheet(item: $openMed, detents: [.medium, .large]) { MedicineSheet(med: $0) }
        .nirSheet(item: $doseSheet) { DoseSheet(dose: $0) }
        .sheet(isPresented: $showAdd) { AddEntrySheet(kind: .medicine) { await doses.load(offline: app.offline) } }
        .task {
            if !app.offline { let r = RefillsVM(); await r.load(); refillOpen = r.openCount }
            if !doses.loaded { await doses.load(offline: app.offline) }
            if Launch.open == "medicine" { openMed = active.first }
        }
        .refreshable { await doses.load(offline: app.offline) }
        .onChange(of: app.careLink) { _, l in if l == "refill" { showRefills = true; app.careLink = nil } }
        .onAppear { if app.careLink == "refill" { showRefills = true; app.careLink = nil } }
    }

    private var emptyDay: some View {
        NirGroup { EmptyState(title: "meds.empty", message: nil, symbol: nil) { Button("meds.add") { showAdd = true }.buttonStyle(.kitPrimary) }.padding(.vertical, 8) }
    }

    // MARK: due now

    @ViewBuilder private var dueSection: some View {
        HomeSection(header: SectionHeader("meds2.due_now", caption: dueNow.isEmpty ? nil : "\(dueNow.count)")) {
            if dueNow.isEmpty {
                NirCard {
                    Label { Text(later.isEmpty && missed.isEmpty ? "today.all_done" : "meds2.nothing_due").font(.ui(16, .uiMedium, relativeTo: .callout)) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(NirColor.accent) }
                        .foregroundStyle(NirColor.ink)
                }
            } else {
                ForEach(dueNow) { d in dueCard(d).transition(.asymmetric(insertion: .opacity, removal: reduce ? .opacity : .scale(scale: 0.92).combined(with: .opacity))) }
            }
        }
        .animation(reduce ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.1), value: dueNow.map(\.id))
    }

    private func dueCard(_ d: Dose) -> some View {
        let tapped = confirming.contains(d.id)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: d.name).font(.display(24, relativeTo: .title2)).tracking(-0.3).foregroundStyle(NirColor.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(verbatim: d.doseText).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(verbatim: Fmt.time(doses.due(d))).font(.nir(.mono, size: 15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
            }
            if false { Text("today.missed_figure").font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink).padding(.horizontal, 10).frame(minHeight: 26).overlay(Capsule().strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))) }
            AdaptiveStack(spacing: 10) {
                Button { take(d) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: tapped ? "checkmark.circle.fill" : "checkmark").symbolEffect(.bounce, value: tapped)
                        Text("meds2.taken_btn")
                    }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityLabel(Text(verbatim: L.t("dose.mark_taken_named", d.name))).accessibilityIdentifier("due-take-\(d.name)")
                Button { Task { await doses.markSkipped(d, toasts: toasts) } } label: { Text("meds2.skip").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityLabel(Text(verbatim: L.t("dose.skip_named", d.name))).accessibilityIdentifier("due-skip-\(d.name)")
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).nirLayered()
        .overlay(alignment: .topTrailing) { if tapped { Image(systemName: "checkmark.circle.fill").font(.system(size: 28)).foregroundStyle(NirColor.accent).padding(14).transition(.scale.combined(with: .opacity)) } }
        .accessibilityElement(children: .contain)
    }

    /// A short pop on the card, then the dose is marked (which also gives the success haptic and the Undo toast).
    private func take(_ d: Dose) {
        guard doses.isOpen(d), !confirming.contains(d.id) else { return }
        if reduce { doses.markTaken(d, toasts: toasts); return }
        _ = withAnimation(.spring(duration: 0.3, bounce: 0.3)) { confirming.insert(d.id) }
        Task { try? await Task.sleep(for: .milliseconds(280)); doses.markTaken(d, toasts: toasts); confirming.remove(d.id) }
    }

    // MARK: missed earlier

    @State private var showMissed = false

    private var missedSection: some View {
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            Button { Haptic.selection(); withAnimation(reduce ? nil : .smooth(duration: 0.25)) { showMissed.toggle() } } label: {
                HStack {
                    Text(verbatim: "\(L.t("meds2.missed")) \u{00B7} \(missed.count)").font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(NirColor.dim).rotationEffect(.degrees(showMissed ? 180 : 0))
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityValue(Text(showMissed ? "common.expanded" : "common.collapsed")).accessibilityIdentifier("missed-toggle")
            if showMissed {
                VStack(spacing: 0) {
                    ForEach(Array(missed.enumerated()), id: \.element.id) { n, d in
                        if n > 0 { KitHairline() }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: d.name).font(.ui(15, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).lineLimit(2).multilineTextAlignment(.leading)
                                Text(verbatim: "\(d.doseText) \u{00B7} \(Fmt.time(d.scheduledAt))").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Button { withAnimation(reduce ? nil : .smooth(duration: 0.2)) { doses.markTaken(d, toasts: toasts) } } label: { Text("meds2.taken_btn").font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.accent).padding(.horizontal, 12).frame(minHeight: 44) }
                                .buttonStyle(.plain).accessibilityLabel(Text(verbatim: L.t("dose.mark_taken_named", d.name)))
                        }
                        .padding(.vertical, 6).frame(minHeight: 56)
                    }
                    KitHairline()
                    Button { skipAll() } label: { Text("meds2.skip_all").font(.ui(15, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).frame(maxWidth: .infinity, minHeight: 48) }
                        .buttonStyle(.plain).accessibilityIdentifier("skip-all")
                }
                .padding(.horizontal, 16).nirLayered().transition(.opacity)
            }
        }
    }

    private func skipAll() {
        let list = missed
        Haptic.light()
        Task { for d in list { await doses.markSkipped(d, toasts: toasts) } }
    }

    // MARK: later, taken

    @State private var showAllLater = false

    private var laterSection: some View {
        HomeSection(header: SectionHeader("meds2.later", caption: "\(later.count)")) {
            VStack(spacing: 0) {
                ForEach(Array((showAllLater ? later : Array(later.prefix(4))).enumerated()), id: \.element.id) { n, d in
                    if n > 0 { KitHairline() }
                    TimelineRow(mark: .pending, title: d.name, time: Fmt.time(d.scheduledAt), subtitle: d.doseText,
                                onToggle: { take(d) },
                                onOpen: { if let m = doses.meds.first(where: { $0.id == d.medicationId }) { openMed = m } else { doseSheet = d } })
                        .nirSwipe(leading: SwipeAct(icon: "checkmark", label: "home.take_now") { take(d) },
                                  trailing: SwipeAct(icon: "forward", label: "today.skip", tint: NirColor.dim2) { Task { await doses.markSkipped(d, toasts: toasts) } })
                }
                if later.count > 4 {
                    KitHairline()
                    Button { Haptic.selection(); withAnimation(reduce ? nil : .smooth(duration: 0.25)) { showAllLater.toggle() } } label: {
                        Text(verbatim: showAllLater ? L.t("meds2.show_less") : L.t("meds2.show_more", later.count - 4)).font(.ui(15, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.accent).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).nirLayered()
        }
    }

    private var doneSection: some View {
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            Button { Haptic.selection(); withAnimation(reduce ? nil : .smooth(duration: 0.25)) { showTaken.toggle() } } label: {
                HStack {
                    Text(verbatim: "\(L.t("meds2.taken")) \u{00B7} \(done.count)").font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(NirColor.dim).rotationEffect(.degrees(showTaken ? 180 : 0))
                }.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(.isHeader).accessibilityValue(Text(showTaken ? "common.expanded" : "common.collapsed"))
            if showTaken {
                VStack(spacing: 0) {
                    ForEach(Array(done.enumerated()), id: \.element.id) { n, d in
                        if n > 0 { KitHairline() }
                        HStack(spacing: 12) {
                            Image(systemName: doses.status(d) == "taken" ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(doses.status(d) == "taken" ? NirColor.accent : NirColor.dim).accessibilityHidden(true)
                            Text(verbatim: "\(d.name) \(d.doseText)").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).lineLimit(2)
                            Spacer(minLength: 8)
                            Text(verbatim: doses.status(d) == "taken" ? Fmt.time(d.scheduledAt) : L.t("dose.skipped")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        }
                        .padding(.vertical, 10).frame(minHeight: 48).accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16).nirLayered().transition(.opacity)
            }
        }
    }

    // MARK: all medicines

    @ViewBuilder private var allMedicines: some View {
        HomeSection(header: SectionHeader("meds2.all", caption: active.isEmpty ? nil : "\(active.count)")) {
            if active.isEmpty && doses.loaded { NirGroup { EmptyState("meds.none_active").padding(.vertical, 8) } }
            else if !active.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(active.enumerated()), id: \.element.id) { n, m in
                        if n > 0 { KitHairline() }
                        Button { Haptic.selection(); openMed = m } label: {
                            HStack(spacing: 12) {
                                IconDisc(symbol: m.source == "doctor" ? "pills" : "pencil")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(verbatim: m.name).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(verbatim: [m.doseText, nextTime(m)].compactMap { $0 }.joined(separator: " \u{00B7} ")).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Chevron()
                            }
                            .padding(.vertical, 10).frame(minHeight: 56).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16).nirLayered()
                Button { showRefills = true } label: {
                    Label { Text("refill.title") + (refillOpen > 0 ? Text(verbatim: "  \u{00B7}  \(L.plural("refill.open_count", refillOpen))") : Text(verbatim: "")) } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
                        .font(.ui(15, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.accent).frame(minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("open-refills")
            }
        }
    }
}

/// One medicine in the shared bottom sheet: what it is, the dose and times, how it went this week, and what you can do (refill, ask, stop).
struct MedicineSheet: View {
    let med: Medication
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(BadgeStore.self) private var badges
    @Environment(\.dismiss) private var dismiss
    @State private var confirmStop = false
    @State private var error: String?
    @State private var requestRefill = false

    /// Taken of due for this medicine on each of the last seven days, as a percentage; a day with nothing due is a gap.
    private var week: [Double?] {
        // Until the earlier days arrive (the sheet asks when it opens) the bars are seven gaps, so nothing jumps.
        guard doses.week.count == 7 else { return Array(repeating: nil, count: 7) }
        return doses.week.map { day in
            let m = day.doses.filter { $0.medicationId == med.id }
            guard !m.isEmpty else { return nil }
            return Double(m.filter { $0.status == "taken" }.count) / Double(m.count) * 100
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: med.name).font(.display(28, relativeTo: .title)).tracking(-0.4).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text(verbatim: med.doseText).font(.ui(17, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.dim2)
                    if med.source == "doctor" { StateChip(.confirmed, "meds.prescribed") } else { StateChip(.draft, "meds.you_added") }
                }
                if let error { Notice(verbatim: error, severity: .info) }
                NirGroup {
                    FactRow(label: "meds.how_to_take", value: med.instructions)
                    FactRow(label: "meds.schedule", value: med.times.isEmpty ? nil : med.times.joined(separator: ", "), mono: true)
                    if med.endDate != nil { FactRow(label: "meds.until_label", value: Fmt.isoDay(med.endDate)) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("meds.last7").font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    NirBars(values: week, height: 64).padding(14).frame(maxWidth: .infinity).nirLayered()
                }
                VStack(spacing: 10) {
                    if med.status == "active" {
                        Button { requestRefill = true } label: { Label("refill.request", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity) }
                            .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("request-refill")
                    }
                    Button { dismiss(); app.ask(L.t("meds.ask_q", med.name)) } label: { Label(L.t("meds.ask_about", med.name), systemImage: "sparkles").frame(maxWidth: .infinity) }
                        .buttonStyle(.kit(.secondary, fullWidth: true))
                    if med.status == "active" {
                        Button(role: .destructive) { confirmStop = true } label: { Text("meds.stop").frame(maxWidth: .infinity) }.buttonStyle(.kit(.destructive, fullWidth: true))
                    }
                }
            }
            .padding(.horizontal, KitLayout.gutter).padding(.top, 28).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .task { if !app.offline { await doses.ensureWeek() } }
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

