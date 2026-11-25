import SwiftUI

@Observable @MainActor
final class HealthVM {
    var vitals: [VitalSummary] = []
    var error: String?
    var report: SyncReport?
    var syncing = false

    func load() async {
        do { vitals = try await APIClient.shared.get("/api/patients/me/vitals/summary", as: [VitalSummary].self) } catch { self.error = error.localizedDescription }
    }

    func sync() async {
        syncing = true; error = nil; defer { syncing = false }
        do {
            #if DEBUG
            if Launch.value("-fakehealth") == nil { try await HealthKitSync.shared.authorize() }
            #else
            try await HealthKitSync.shared.authorize()
            #endif
            report = try await HealthKitSync.shared.sync()
            await load()
        } catch { self.error = error.localizedDescription }
    }
}

struct HealthView: View {
    @State private var vm = HealthVM()
    @AppStorage("lastHealthSync") private var last: Double = 0

    var body: some View {
        ScreenScroll {
            if let e = vm.error { ErrorBanner(message: e) }
            Card(title: "health.apple") {
                Text("health.apple_help").font(.subheadline).foregroundStyle(Color.muted)
                Button { Task { await vm.sync() } } label: { Text(vm.syncing ? "health.syncing" : "health.sync") }
                    .buttonStyle(PrimaryButton()).disabled(vm.syncing).accessibilityIdentifier("sync-health")
                if let r = vm.report {
                    Text(L.t("health.result", r.found, r.inserted, r.duplicates)).font(.subheadline)
                    if r.skipped > 0 { Text(L.t("health.skipped", r.skipped)).font(.caption).foregroundStyle(Color.draft) }
                }
                if let d = UserDefaults.standard.object(forKey: "lastHealthSync") as? Date {
                    Text(L.t("health.last", d.formatted(.dateTime.day().month().hour().minute().locale(L.locale)))).font(.caption).foregroundStyle(Color.muted)
                }
                #if DEBUG
                Button("Add sample data to Apple Health (debug)") { Task { do { try await HealthKitSync.shared.writeSamples() } catch { vm.error = error.localizedDescription } } }
                    .font(.caption).accessibilityIdentifier("seed-health")
                #endif
            }
            Card(title: "health.week") {
                if vm.vitals.isEmpty { Text("health.none").foregroundStyle(Color.muted) }
                ForEach(vm.vitals) { v in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(L.t("vital.\(v.type)")).font(.body.weight(.semibold))
                            Text(L.t("health.avg", v.avg7d.formatted(.number.precision(.fractionLength(0...1))), v.unit)).font(.caption).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        Text(v.latest.value2.map { "\(Int(v.latest.value))/\(Int($0))" } ?? v.latest.value.formatted(.number.precision(.fractionLength(0...1)))).font(.title3.bold())
                        Badge(text: L.t("flag.\(v.latest.flag)"), tone: v.latest.flag == "normal" ? .ok : (v.latest.flag == "critical" ? .danger : .draft))
                    }
                    Divider()
                }
            }
        }
        .navigationTitle("tab.health")
        .task {
            await vm.load()
            #if DEBUG
            if Launch.value("-seedhealth") != nil && Launch.value("-fakehealth") == nil { do { try await HealthKitSync.shared.writeSamples() } catch { vm.error = error.localizedDescription } }
            if Launch.value("-autosync") != nil || Launch.value("-seedhealth") != nil { await vm.sync() }
            #endif
        }
        .refreshable { await vm.load() }
    }
}
