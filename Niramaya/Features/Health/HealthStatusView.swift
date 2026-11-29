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
            KitPageTitle("health.title")
            if let error { Notice(verbatim: error, severity: .info) }
            if !hc.available { Notice("health.unavailable", severity: .info) }

            if !hc.asked && !forceDenied { primer } else {
                connection
                if noneConnected { denied } else { values }
            }
            manual
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await hc.refreshAsked(); await hc.loadStatus(); await conns.load(offline: app.offline); await loadVitals() }
        .refreshable { await doSync() }
        .onChange(of: kind) { _, _ in formError = nil }
    }

    // MARK: connection, primer, denied

    private var primer: some View {
        NirGroup(header: "health.primer.title") {
            ForEach(HType.allCases) { t in Row(icon: t.icon, title: Text(LocalizedStringKey(t.nameKey))) }
            Button { Task { await connect() } } label: { Text("health.connect").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).padding(.vertical, 14).accessibilityIdentifier("connect-health")
        }
    }

    private var connection: some View {
        let local = app.lastHealthSync
        return NirGroup {
            VStack(alignment: .leading, spacing: 0) {
                ConnectionRow(icon: "heart.text.square", name: L.t("health.source.apple"), status: forceDenied ? .notConnected : conns.healthStatus(local: local, hasSamples: !hc.lastSample.isEmpty),
                              facts: [ConnectionFact("connection.last_sync", date: conns.lastSync(local: local))])
                Button { Task { await doSync() } } label: {
                    HStack(spacing: 6) { if showSpinner { ProgressView() } else { Image(systemName: "arrow.triangle.2.circlepath") }; Text("health.sync_now") }
                        .frame(minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain).foregroundStyle(NirColor.accent).padding(.leading, 40).padding(.bottom, 6)
                .disabled(hc.syncing).accessibilityIdentifier("sync-health")
                if let r = hc.lastReport {
                    Text(L.t(r.failed > 0 ? "health.sync_failed" : "health.sync_result", r.failed > 0 ? r.failed : r.inserted, r.updated, r.duplicates)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).padding(.leading, 40).padding(.bottom, r.skipped > 0 ? 2 : 10)
                    if r.skipped > 0 {
                        Text(L.t("health.skipped", r.skipped)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).padding(.leading, 40).padding(.bottom, 10)
                    }
                }
                if let phone = hc.phoneStepsToday, hc.lastSample[.steps] != nil {
                    Text(L.t("health.steps_compare", Int(phone.rounded()).formatted(.number.locale(L.locale)), serverStepsToday.formatted(.number.locale(L.locale))))
                        .font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).padding(.leading, 40).padding(.bottom, 10)
                }
            }
        }
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: 12) {
            Notice("health.denied.notice", severity: .info)
            Button { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } label: { Text("health.open_settings").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("open-settings-health")
        }
    }

    // MARK: latest values

    private struct Reading { let value: String?; let unit: String?; let at: Date?; let source: String?; let trend: [Double?] }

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
            NirGroup(header: "health.recent") {
                ForEach(HType.allCases) { t in
                    let r = reading(t)
                    VStack(alignment: .leading, spacing: 8) {
                        AdaptiveStack(spacing: 8, alignment: .firstTextBaseline) {
                            Label { Text(LocalizedStringKey(t.nameKey)).font(.ui(15, .uiMedium, relativeTo: .subheadline)) } icon: { Image(systemName: t.icon).font(.system(size: 14)) }
                                .foregroundStyle(NirColor.dim2)
                            Spacer(minLength: 8)
                            if let at = r.at {
                                Text(verbatim: "\(sourceName(r.source)), \(Fmt.ago(at))").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.trailing)
                            }
                        }
                        HStack(alignment: .bottom, spacing: 16) {
                            NirFigure(value: r.value, unit: r.unit.map { LocalizedStringKey($0) }, scale: .large)
                            if r.value != nil { NirTrend(points: r.trend, height: 40).frame(maxWidth: .infinity) }
                        }
                    }
                    .padding(.vertical, 14)
                    .accessibilityElement(children: .combine)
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

    private var manual: some View {
        NirGroup(header: "health.add_by_hand") {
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
                Button { Task { await save() } } label: { Text("health.save_reading") }.buttonStyle(.kit(.primary, fullWidth: true)).disabled(!formValid || saving).accessibilityIdentifier("save-reading")
            }
            .padding(.vertical, 14)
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
