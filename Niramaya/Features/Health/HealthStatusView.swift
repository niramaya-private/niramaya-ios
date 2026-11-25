import SwiftUI

struct HealthStatusView: View {
    @Environment(AppState.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.openURL) private var openURL
    @State private var hc = HealthSyncCenter.shared
    @State private var recent: [VitalRow] = []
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
        ScreenScroll(spacing: Space.l) {
            PageHeader("health.title")
            if let error { Notice(verbatim: error, severity: .check) }
            if !hc.available && !Launch.has("-fakehealth") { Notice("health.unavailable", severity: .info) }

            if !hc.asked && !forceDenied { primer } else { syncCard }

            if !hc.asked && !forceDenied { EmptyView() } else if noneConnected { denied } else {
                SectionLabel("health.what_we_read")
                RowGroup {
                    ForEach(HType.allCases) { t in
                        let d = forceDenied ? nil : hc.lastSample[t]
                        Row(icon: t.icon, title: Text(LocalizedStringKey(t.nameKey)), subtitle: Text(verbatim: d.map { L.t("health.last_sample", Fmt.ago($0)) } ?? L.t("health.no_readings"))) {
                            if d != nil { StateChip(.confirmed, "health.connected") } else { StateChip(.unknown, "health.no_data") }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("health.only_read").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
            }

            manual
            recentList
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await hc.refreshAsked(); await hc.loadStatus(); await loadRecent() }
        .refreshable { await doSync() }
        .onChange(of: kind) { _, _ in formError = nil }
    }

    // MARK: primer, sync, denied

    private var primer: some View {
        Card {
            HStack(spacing: Space.m) { NirmayaView(state: .idle, size: 56); Text("health.primer.title").font(.display(24, relativeTo: .title2)).foregroundStyle(Color.ink) }
            Text("health.primer.body").font(.bodyUI).foregroundStyle(Color.muted)
            ForEach(HType.allCases) { t in Label(LocalizedStringKey(t.nameKey), systemImage: t.icon).font(.bodyUI).foregroundStyle(Color.ink) }
            Text("health.primer.never").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted)
            Button { Task { await connect() } } label: { Text("health.connect") }.buttonStyle(.primary).accessibilityIdentifier("connect-health")
        }
    }

    private var syncCard: some View {
        Card {
            AdaptiveStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.lastHealthSync.map { L.t("health.last_synced", Fmt.ago($0)) } ?? L.t("health.never_synced")).font(.rowTitle).foregroundStyle(Color.ink)
                    Text("health.updates_itself").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
                Button { Task { await doSync() } } label: {
                    HStack(spacing: 6) { if showSpinner { ProgressView() } else { Image(systemName: "arrow.triangle.2.circlepath") }; Text("health.sync_now") }
                }.buttonStyle(SecondaryButtonStyle()).fixedSize().disabled(hc.syncing).accessibilityIdentifier("sync-health")
            }
            if let r = hc.lastReport {
                Text(L.t("health.result", r.found, r.inserted, r.duplicates)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
                if r.skipped > 0 { Text(L.t("health.skipped", r.skipped)).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.check) }
            }
        }
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Notice("health.denied.notice", severity: .info)
            RowGroup {
                ForEach(HType.allCases) { t in
                    Row(icon: t.icon, title: Text(LocalizedStringKey(t.nameKey)), subtitle: Text("health.not_allowed_or_none")) { StateChip(.unknown, "health.no_data") }.accessibilityElement(children: .combine)
                }
            }
            Button { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } label: { Text("health.open_settings") }.buttonStyle(.primary).accessibilityIdentifier("open-settings-health")
            Text("health.settings_path").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
            Text("health.add_by_hand_instead").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.accentText)
        }
    }

    // MARK: manual entry

    private var manual: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            SectionLabel("health.add_by_hand")
            Card {
                Segments(options: [(.bp, "vital.blood_pressure"), (.glucose, "vital.blood_glucose"), (.weight, "vital.weight")], selection: $kind)
                switch kind {
                case .bp:
                    AdaptiveStack(spacing: Space.m, alignment: .top) {
                        Field(label: "health.systolic", text: $sys, mono: true, keyboard: .numberPad, unit: "mmHg", id: "bp-sys")
                        Field(label: "health.diastolic", text: $dia, mono: true, keyboard: .numberPad, unit: "mmHg", id: "bp-dia")
                    }
                case .glucose: Field(label: "vital.blood_glucose", text: $glu, mono: true, keyboard: .decimalPad, unit: "mg/dL", id: "glucose")
                case .weight: Field(label: "vital.weight", text: $wt, mono: true, keyboard: .decimalPad, unit: "kg", id: "weight")
                }
                DatePicker("health.when", selection: $when, in: ...Date(), displayedComponents: [.date, .hourAndMinute]).font(.bodyUI).frame(minHeight: Space.rowMin)
                HStack { Chip(text: Text("health.source_you"), icon: "person", fg: .accentText); StateChip(.draft, "health.chip_by_you") }
                if let formError { Notice(verbatim: formError, severity: .check) }
                Button { Task { await save() } } label: { Text("health.save_reading") }.buttonStyle(.primary).disabled(!formValid || saving).accessibilityIdentifier("save-reading")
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
            await loadRecent()
        } catch let e as APIError where e.status == 422 { formError = L.t("health.reading_refused"); Haptic.warning() }
        catch { formError = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    // MARK: recent

    @ViewBuilder private var recentList: some View {
        if !recent.isEmpty {
            SectionLabel("health.recent")
            RowGroup {
                ForEach(recent) { v in
                    Row(title: Text(LocalizedStringKey("vital.\(v.type)")), subtitle: Text(verbatim: v.measuredAt.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(L.locale)))) {
                        Text(verbatim: (v.value2.map { "\(Int(v.value))/\(Int($0))" } ?? v.value.formatted(.number.precision(.fractionLength(0...1)))) + " " + (v.unit ?? "")).font(.data(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.ink)
                        sourceChip(v.source)
                    }
                }
            }
        }
    }

    @ViewBuilder private func sourceChip(_ s: String?) -> some View {
        switch s {
        case "manual": Chip(text: Text("health.source.you"), icon: "person", fg: .accentText)
        case "device": Chip(text: Text("health.source.device"), icon: "sensor", fg: .muted)
        case "doctor": Chip(text: Text("health.source.doctor"), icon: "stethoscope", fg: .muted)
        default: Chip(text: Text("health.source.apple"), icon: "heart.fill", fg: .accentText)
        }
    }

    private func loadRecent() async { recent = (try? await APIClient.shared.get("/api/patients/me/vitals?days=14&limit=12", as: [VitalRow].self)) ?? [] }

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
        do { try await hc.sync(app); await hc.loadStatus(); await loadRecent() }
        catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }
}
