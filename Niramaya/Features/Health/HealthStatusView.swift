import SwiftUI

/// Apple Health: what is connected, the latest value of each reading with its unit, time and a trend, and manual entry.
/// Every value comes from the API (which holds what the phone synced) or from HealthKit. No data is a dash.
struct HealthStatusView: View {
    @Environment(AppState.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var hc = HealthSyncCenter.shared
    @State private var conns = ConnectionsStore()
    @State private var vitals: [VitalRow] = []
    @State private var vitalsLoaded = false
    @State private var error: String?
    @State private var showSpinner = false
    @State private var forceDenied = Launch.open == "healthdenied"
    @State private var metric: HType?
    @State private var showAdd = false
    @Environment(\.dynamicTypeSize) private var dtype

    // manual entry
    enum Kind: Hashable { case bp, glucose, weight }
    @State private var kind: Kind = .bp
    @State private var sys = ""; @State private var dia = ""; @State private var glu = ""; @State private var wt = ""
    @State private var when = Date()
    @State private var saving = false
    @State private var formError: String?

    private var connectedCount: Int { hc.lastSample.count }
    private var noneConnected: Bool { hc.statusLoaded && connectedCount == 0 && hc.asked || forceDenied }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("health.title", subtitle: "health.sub", icon: "heart.text.square")
            if let error { Notice(verbatim: error, severity: .info) }
            if !hc.available { Notice("health.unavailable", severity: .info) }

            if !hc.asked && !forceDenied { primer } else {
                connection
                if noneConnected { denied } else { values }
            }
            addReadingButton
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await hc.refreshAsked(); await hc.loadStatus(); await conns.load(offline: app.offline); await loadVitals(); if let m = Launch.value("-metric").flatMap(HType.init(rawValue:)) { metric = m } }
        .refreshable { await doSync() }
        .onChange(of: kind) { _, _ in formError = nil }
        .nirSheet(item: $metric, detents: [.medium, .large]) { t in
            HealthMetricSheet(type: t, rows: vitals.filter { $0.type == t.rawValue }, reading: reading(t), sourceName: sourceName, onAdd: kindFor(t).map { k in { metric = nil; kind = k; Task { try? await Task.sleep(for: .milliseconds(350)); showAdd = true } } })
        }
        .nirSheet(isPresented: $showAdd, detents: [.large]) { addSheet }
    }

    // MARK: connection, primer, denied

    private var primer: some View {
        NirGroup(header: "health.primer.title") {
            ForEach(HType.allCases) { t in Row(icon: t.icon, title: Text(LocalizedStringKey(t.nameKey))) }
            Button { Task { await connect() } } label: { Text("health.connect").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).padding(.vertical, 14).accessibilityIdentifier("connect-health")
        }
    }

    /// Sync status as one card: how fresh it is, Sync now, and what the phone has next to what the doctor was sent.
    private var connection: some View {
        let local = app.lastHealthSync
        let status = forceDenied ? ConnectionStatus.notConnected : conns.healthStatus(local: local, hasSamples: !hc.lastSample.isEmpty)
        let last = conns.lastSync(local: local)
        return NirCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "heart.text.square.fill").font(.system(size: 20)).foregroundStyle(NirColor.accent).frame(width: 44, height: 44).background(NirColor.mintSoft, in: Circle()).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: L.t("health.source.apple")).font(.ui(16, .uiStrong, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                        HStack(spacing: 6) {
                            Circle().fill(status == .connected ? NirColor.accent : NirColor.dim).frame(width: 8, height: 8).accessibilityHidden(true)
                            Text(verbatim: last.map { L.t("health.synced_ago", Fmt.ago($0)) } ?? L.t(status == .unknown ? "state.unknown" : "connection.not_connected")).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if let phone = hc.phoneStepsToday, hc.lastSample[.steps] != nil {
                    HStack(alignment: .top, spacing: 12) {
                        syncFigure(Int(phone.rounded()).formatted(.number.locale(L.locale)), "health.in_apple")
                        syncFigure(serverStepsToday.formatted(.number.locale(L.locale)), "health.sent")
                    }
                }
                if let r = hc.lastReport {
                    Text(L.t(r.failed > 0 ? "health.sync_failed" : "health.sync_result", r.failed > 0 ? r.failed : r.inserted, r.updated, r.duplicates)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                    if r.skipped > 0 { Text(L.t("health.skipped", r.skipped)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                }
                Button { Task { await doSync() } } label: {
                    HStack(spacing: 8) { if showSpinner { ProgressView().tint(NirColor.onAccent) } else { Image(systemName: "arrow.triangle.2.circlepath") }; Text("health.sync_now") }.frame(maxWidth: .infinity)
                }
                .buttonStyle(.kit(.primary, fullWidth: true)).disabled(hc.syncing).accessibilityIdentifier("sync-health")
            }
        }
    }

    private func syncFigure(_ value: String, _ caption: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value).font(.nir(.mono, size: 24, relativeTo: .title2)).foregroundStyle(NirColor.ink).lineLimit(1).minimumScaleFactor(0.5)
            Text(caption).font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.tile, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: 12) {
            Notice("health.denied.notice", severity: .info)
            Button { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } label: { Text("health.open_settings").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("open-settings-health")
        }
    }

    // MARK: latest values

    typealias Reading = HealthStatusViewReading

    private func reading(_ t: HType) -> Reading {
        let rows = vitals.filter { $0.type == t.rawValue }
        guard let newest = rows.max(by: { $0.measuredAt < $1.measuredAt }) else { return Reading(value: nil, unit: nil, at: nil, source: nil, trend: []) }
        let cal = Calendar.current, start = cal.startOfDay(for: Date())
        // Fourteen days, oldest first. A day with nothing on file is a gap in the line, never a zero.
        let trend: [Double?] = (0..<14).reversed().map { back in
            guard let day = cal.date(byAdding: .day, value: -back, to: start) else { return nil }
            let d = rows.filter { cal.isDate($0.measuredAt, inSameDayAs: day) }
            if d.isEmpty { return nil }
            return t == .steps ? d.reduce(0) { $0 + $1.value } : d.max(by: { $0.measuredAt < $1.measuredAt })?.value
        }
        let value: String
        if t == .steps {
            let day = rows.filter { cal.isDate($0.measuredAt, inSameDayAs: newest.measuredAt) }
            value = Int(day.reduce(0) { $0 + $1.value }.rounded()).formatted(.number.locale(L.locale))
        } else if let v2 = newest.value2 { value = "\(Int(newest.value.rounded()))/\(Int(v2.rounded()))" }
        else { value = newest.value.formatted(.number.precision(.fractionLength(0...1)).locale(L.locale)) }
        return Reading(value: value, unit: newest.unit == "count" ? nil : newest.unit, at: newest.measuredAt, source: newest.source, trend: trend)
    }

    @ViewBuilder private var values: some View {
        if !vitalsLoaded { SkeletonList(rows: 3) } else {
            if hc.statusLoaded && hc.asked && hc.lastSample[.steps] == nil {
                VStack(alignment: .leading, spacing: 12) {
                    Notice("health.steps_unreadable", severity: .info)
                    Button { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } label: { Text("health.open_settings").frame(maxWidth: .infinity) }
                        .buttonStyle(.kit(.primary, fullWidth: true))
                }
            }
            VStack(alignment: .leading, spacing: HomeLayout.inner) {
                SectionHeader("health.recent")
                LazyVGrid(columns: dtype.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(HType.allCases) { t in
                        let r = reading(t)
                        NirMetricTile(icon: t.icon, title: LocalizedStringKey(t.nameKey), value: r.value, unit: r.unit.map { LocalizedStringKey($0) },
                                      detail: r.at.map { "\(sourceName(r.source)), \(Fmt.ago($0))" }, action: { metric = t }) {
                            if t == .steps || t == .sleep { NirBars(values: Array(r.trend.suffix(7))) } else { NirSpark(points: r.trend) }
                        }
                    }
                }
            }
        }
    }

    /// Today's steps as the API holds them (local day), to show next to what Apple Health says on this phone.
    private var serverStepsToday: Int {
        let cal = Calendar.current
        return Int(vitals.filter { $0.type == HType.steps.rawValue && cal.isDateInToday($0.measuredAt) }.reduce(0) { $0 + $1.value }.rounded())
    }

    private func sourceName(_ s: String?) -> String {
        switch s { case "manual": L.t("health.source.you"); case "device": L.t("health.source.device"); case "doctor": L.t("health.source.doctor"); default: L.t("health.source.apple") }
    }

    // MARK: manual entry

    private func kindFor(_ t: HType) -> Kind? {
        switch t { case .bloodPressure: .bp; case .glucose: .glucose; case .weight: .weight; default: nil }
    }

    /// The one primary action of the page: add a reading by hand.
    private var addReadingButton: some View {
        Button { Haptic.selection(); showAdd = true } label: { Label("health.add_by_hand", systemImage: "plus").frame(maxWidth: .infinity) }
            .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("add-reading").nirEntrance(4)
    }

    private var addSheet: some View {
        NirSheet(title: "health.add_by_hand") {
            VStack(alignment: .leading, spacing: 14) {
                Segments(options: [(.bp, "vital.blood_pressure"), (.glucose, "vital.blood_glucose"), (.weight, "vital.weight")], selection: $kind)
                switch kind {
                case .bp:
                    AdaptiveStack(spacing: 12, alignment: .top) {
                        Field(label: "health.systolic", text: $sys, mono: true, keyboard: .numberPad, unit: "mmHg", id: "bp-sys")
                        Field(label: "health.diastolic", text: $dia, mono: true, keyboard: .numberPad, unit: "mmHg", id: "bp-dia")
                    }
                case .glucose: Field(label: "vital.blood_glucose", text: $glu, mono: true, keyboard: .decimalPad, unit: "mg/dL", id: "glucose")
                case .weight: Field(label: "vital.weight", text: $wt, mono: true, keyboard: .decimalPad, unit: "kg", id: "weight")
                }
                DatePicker("health.when", selection: $when, in: ...Date(), displayedComponents: [.date, .hourAndMinute]).font(.ui(15)).frame(minHeight: 44)
                if let formError { Notice(verbatim: formError, severity: .info) }
                HStack { StateChip(.draft, "health.chip_by_you"); Spacer(minLength: 0) }
                Button { Task { await save(); if formError == nil { showAdd = false } } } label: { Text("health.save_reading").frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true)).disabled(!formValid || saving).accessibilityIdentifier("save-reading")
            }
        }
    }

    private var formValid: Bool {
        switch kind { case .bp: Double(sys) != nil && Double(dia) != nil; case .glucose: Double(glu.replacingOccurrences(of: ",", with: ".")) != nil; case .weight: Double(wt.replacingOccurrences(of: ",", with: ".")) != nil }
    }

    private func save() async {
        saving = true; formError = nil; defer { saving = false }
        let item: VitalItem
        let stamp = JSON.iso(when)
        switch kind {
        case .bp: item = VitalItem(type: "blood_pressure", value: Double(sys) ?? 0, value2: Double(dia), measuredAt: stamp, source: "manual", externalId: "manual-\(UUID().uuidString)")
        case .glucose: item = VitalItem(type: "blood_glucose", value: Double(glu.replacingOccurrences(of: ",", with: ".")) ?? 0, measuredAt: stamp, source: "manual", externalId: "manual-\(UUID().uuidString)")
        case .weight: item = VitalItem(type: "weight", value: Double(wt.replacingOccurrences(of: ",", with: ".")) ?? 0, measuredAt: stamp, source: "manual", externalId: "manual-\(UUID().uuidString)")
        }
        do {
            let _: BatchResult = try await APIClient.shared.post("/api/patients/me/vitals/batch", ["items": [item]])
            Haptic.success(); toasts.say(L.t("health.saved")); sys = ""; dia = ""; glu = ""; wt = ""
            await loadVitals()
        } catch let e as APIError where e.status == 422 { formError = L.t("health.reading_refused"); Haptic.warning() }
        catch { formError = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    private func loadVitals() async {
        if let v = try? await APIClient.shared.get("/api/patients/me/vitals?days=14&limit=1000", as: [VitalRow].self) { vitals = v }
        vitalsLoaded = true
    }

    // MARK: actions

    private func connect() async {
        do {
            try await hc.requestAccess()
            await doSync()
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    private func doSync() async {
        error = nil
        let spinner = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { showSpinner = true } }
        defer { spinner.cancel(); showSpinner = false }
        Haptic.light()
        do { try await hc.sync(app); await hc.loadStatus(); await conns.load(offline: app.offline); await loadVitals() }
        catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }
}


/// One reading type in the shared bottom sheet: the latest value, where it came from, a fourteen day chart with gaps for days with nothing,
/// and the last readings as the API holds them. No judgement is made here.
struct HealthMetricSheet: View {
    let type: HType
    let rows: [VitalRow]
    let reading: HealthStatusViewReading
    let sourceName: (String?) -> String
    var onAdd: (() -> Void)?
    @State private var days = 14
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var trend: [Double?] { Array(reading.trend.suffix(days)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    IconTile(symbol: type.icon, size: 44)
                    Text(LocalizedStringKey(type.nameKey)).font(.display(26, relativeTo: .title2)).foregroundStyle(NirColor.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                }
                NirFigure(value: reading.value, unit: reading.unit.map { LocalizedStringKey($0) }, caption: reading.at.map { LocalizedStringKey("\(sourceName(reading.source)), \(Fmt.ago($0))") }, scale: .hero)
                ChipTabs(options: [(7, LocalizedStringKey("trend.range.7")), (14, LocalizedStringKey("trend.range.14"))], selection: $days)
                Group { if type == .steps || type == .sleep { NirBars(values: trend, height: 120) } else { NirSpark(points: trend, height: 120) } }
                    .padding(14).frame(maxWidth: .infinity).nirLayered()
                    .animation(reduce ? nil : .smooth(duration: 0.3), value: days)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: L.t("trend.a11y", L.t(type.nameKey), "\(days)")))
                    .accessibilityValue(Text(verbatim: reading.value ?? L.t("state.unknown")))
                if !rows.isEmpty {
                    PageSection(title: "health.last_readings", index: 0) {
                        ForEach(rows.sorted { $0.measuredAt > $1.measuredAt }.prefix(6)) { r in
                            HStack {
                                Text(verbatim: r.value2.map { "\(Int(r.value.rounded()))/\(Int($0.rounded()))" } ?? r.value.formatted(.number.precision(.fractionLength(0...1)).locale(L.locale))).font(.nir(.mono, size: 16, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                                Spacer()
                                Text(verbatim: Day.dateTime(r.measuredAt)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                            }.padding(.vertical, 12).accessibilityElement(children: .combine)
                        }
                    }
                }
                if let onAdd {
                    Button { Haptic.selection(); onAdd() } label: { Label("health.add_by_hand", systemImage: "plus").frame(maxWidth: .infinity) }
                        .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("metric-add")
                }
            }
            .padding(.horizontal, KitLayout.gutter).padding(.top, 28).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }
}

/// The latest value of one reading type with its unit, time, source and a fourteen day trend (nil is a day with nothing on file).
struct HealthStatusViewReading { let value: String?; let unit: String?; let at: Date?; let source: String?; let trend: [Double?] }
