import SwiftUI

/// What the clinic holds about you for safety checks. Your edits are Drafts until a clinician confirms them.
struct SafetyInfoView: View {
    @Environment(DoseStore.self) private var doses
    @Environment(AppState.self) private var app
    @State private var allergies: [Allergy] = []
    @State private var conditions: [Condition] = []
    @State private var areas: [BodyArea] = []
    @State private var meds: [Medication] = []
    @State private var add: AddEntrySheet.Kind?
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        ScreenScroll(spacing: 16) {
            KitPageTitle("safety.info.title")
            Notice("safety.info.notice")
            if let error { Notice(verbatim: error, severity: .info) { Task { await load() } } }

            KitSectionHead("safety.allergies")
            RowGroup {
                ForEach(allergies) { a in Row(title: Text(verbatim: a.substance), subtitle: Text(verbatim: [a.reaction, a.severity.map { L.t("severity.\($0)") }].compactMap { $0 }.joined(separator: ", "))) { StateChip(.draft, "safety.chip_waiting") } }
                if allergies.isEmpty && loaded { Row(title: Text("safety.none_recorded")) { StateChip(.unknown, "safety.chip_not_asked") } }
                addRow("safety.add_allergy", .allergy)
            }

            KitSectionHead("safety.conditions")
            RowGroup {
                ForEach(conditions) { c in Row(title: Text(verbatim: c.name), subtitle: Text(LocalizedStringKey("status." + c.status))) { StateChip(.draft, "safety.chip_waiting") } }
                if conditions.isEmpty && loaded { Row(title: Text("safety.none_recorded")) { StateChip(.unknown, "safety.chip_not_asked") } }
                addRow("safety.add_condition", .condition)
            }

            KitSectionHead("safety.medicines")
            RowGroup {
                ForEach(meds.filter { $0.status == "active" }) { m in
                    Row(title: Text(verbatim: m.name), subtitle: Text(verbatim: m.doseText), mono: true) { if m.source == "doctor" { StateChip(.confirmed) } else { StateChip(.draft) } }
                }
                Button { app.tab = 1 } label: { Row(icon: "pills", title: Text("safety.open_medicines")) { Chevron() } }.buttonStyle(.plain)
            }

            KitSectionHead("safety.where_hurts")
            RowGroup {
                ForEach(areas.filter { $0.status != "implant" }) { a in areaRow(a) }
                addRow("safety.add_area", .area)
            }

            KitSectionHead("safety.other")
            RowGroup {
                ForEach(areas.filter { $0.status == "implant" }) { a in areaRow(a) }
                Row(title: Text("safety.implants")) { StateChip(.unknown, "safety.chip_not_asked") }
                addRow("safety.add_implant", .implant)
                Row(title: Text("safety.pregnancy")) { StateChip(.unknown, "safety.chip_not_asked") }
            }
            Text("safety.unknown_note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $add) { k in AddEntrySheet(kind: k) { await load() } }
        .task { await load() }
        .refreshable { await load() }
    }

    private func areaRow(_ a: BodyArea) -> some View {
        Row(title: Text(LocalizedStringKey("area." + a.area)), subtitle: Text(verbatim: [a.side.map { L.t("side.\($0)") }, a.note].compactMap { $0 }.joined(separator: ", "))) {
            if a.confirmed { StateChip(.confirmed) } else { StateChip(.draft, "safety.chip_waiting") }
        }
    }

    private func addRow(_ key: LocalizedStringKey, _ kind: AddEntrySheet.Kind) -> some View {
        Button { add = kind } label: { Row(icon: "plus", title: Text(key)).foregroundStyle(NirColor.ink) }.buttonStyle(.plain)
    }

    private func load() async {
        do {
            async let a: [Allergy] = APIClient.shared.get("/api/patients/me/allergies")
            async let c: [Condition] = APIClient.shared.get("/api/patients/me/conditions")
            async let b: [BodyArea] = APIClient.shared.get("/api/patients/me/body-areas")
            async let m: [Medication] = APIClient.shared.get("/api/patients/me/medications")
            (allergies, conditions, areas, meds) = try await (a, c, b, m)
            error = nil
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
        loaded = true
    }
}
