import SwiftUI

struct Vaccination: Decodable, Identifiable, Hashable {
    let id: String
    let vaccine: String
    let doseNumber: Int?
    let administeredOn: String?
    let provider: String?
    let batch: String?
    let source: String?
    let status: String
    let confirmedAt: Date?

    var isConfirmed: Bool { status == "confirmed" }
    var date: Date? { Day.parse(administeredOn) }
}

private struct VaxBody: Encodable { let vaccine: String; let dose_number: Int?; let administered_on: String; let provider: String?; let batch: String? }
private struct Deleted: Decodable { let deleted: Bool? }

@Observable @MainActor
final class VaccinationsVM {
    var items: [Vaccination] = []
    var loaded = false
    var error: String?
    var busy = false

    func load() async {
        do { items = try await APIClient.shared.get("/api/patients/me/vaccinations", as: [Vaccination].self); error = nil }
        catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    func save(id: String?, vaccine: String, dose: Int?, date: Date, provider: String, batch: String) async throws {
        busy = true; defer { busy = false }
        let p = provider.trimmingCharacters(in: .whitespaces), b = batch.trimmingCharacters(in: .whitespaces)
        let body = VaxBody(vaccine: vaccine.trimmingCharacters(in: .whitespaces), dose_number: dose, administered_on: Day.iso(date), provider: id == nil ? (p.isEmpty ? nil : p) : p, batch: id == nil ? (b.isEmpty ? nil : b) : b)
        if let id { let _: Vaccination = try await APIClient.shared.call("PATCH", "/api/patients/me/vaccinations/\(id)", body: body) }
        else { let _: Vaccination = try await APIClient.shared.post("/api/patients/me/vaccinations", body) }
        Haptic.success()
        await load()
    }

    func delete(_ v: Vaccination) async {
        busy = true; defer { busy = false }
        do { let _: Deleted = try await APIClient.shared.delete("/api/patients/me/vaccinations/\(v.id)"); Haptic.rigid(); await load() }
        catch { self.error = error.careText; await load() }
    }
}

/// The patient's vaccination record. A row the patient added is Draft until a doctor confirms it; a confirmed row is locked.
/// Nothing is scheduled or computed: a gap in the record is Unknown, so no "due" or "missing" is ever shown.
struct VaccinationsView: View {
    @State private var vm = VaccinationsVM()
    @State private var editing: Vaccination?
    @State private var adding = false
    @State private var confirmDelete: Vaccination?

    private var years: [(year: Int, items: [Vaccination])] {
        let cal = Calendar.current
        let d = Dictionary(grouping: vm.items) { $0.date.map { cal.component(.year, from: $0) } ?? 0 }
        return d.keys.sorted(by: >).map { ($0, d[$0]!.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) }
    }
    private var waiting: Int { vm.items.filter { !$0.isConfirmed }.count }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("vax.title", subtitle: "vax.sub", icon: "syringe")
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
            if !vm.loaded { SkeletonList(rows: 3) }
            else if vm.items.isEmpty && vm.error == nil { FriendlyEmpty(symbol: "syringe", title: "vax.empty", reason: "vax.empty.reason", actionTitle: "vax.add") { adding = true } }
            else if !vm.items.isEmpty {
                SummaryHero(headline: L.t("vax.hero.recorded", vm.items.count), caption: waiting > 0 ? L.t("vax.hero.waiting", waiting) : L.t("vax.hero.all_confirmed"),
                            detail: vm.items.compactMap(\.date).max().map { L.t("vax.hero.latest", Day.long($0)) }, icon: "syringe")
                ForEach(Array(years.enumerated()), id: \.element.year) { n, y in
                    PageSection(title: nil, index: 2 + n) {
                        ForEach(y.items) { v in row(v) }
                    }
                    .overlay(alignment: .topLeading) { EmptyView() }
                }
                Button { adding = true } label: { Label("vax.add", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("vax-add")
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
        .refreshable { await vm.load() }
        .sheet(isPresented: $adding) { VaccinationSheet(vm: vm, existing: nil) }
        .sheet(item: $editing) { VaccinationSheet(vm: vm, existing: $0) }
        .confirmationDialog(Text("vax.delete.confirm"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("vax.delete", role: .destructive) { if let v = confirmDelete { Task { await vm.delete(v) } } }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func row(_ v: Vaccination) -> some View {
        Button { if !v.isConfirmed, !NirSwipe.active { Haptic.selection(); editing = v } } label: {
            RichRow(icon: "syringe", title: Text(verbatim: v.vaccine + (v.doseNumber.map { " \u{00B7} " + L.t("vax.dose_n", $0) } ?? "")),
                    subtitle: Text(verbatim: [Fmt.isoDay(v.administeredOn), v.provider, v.batch.flatMap { $0.isEmpty ? nil : L.t("vax.batch_n", $0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")), chevron: false) {
                VStack(alignment: .trailing, spacing: 4) {
                    if v.isConfirmed { StateChip(.confirmed) } else { StateChip(.draft) }
                    if v.isConfirmed { Image(systemName: "lock").font(.system(size: 11)).foregroundStyle(NirColor.dim).accessibilityLabel(Text("vax.locked")) }
                }
            }
        }
        .buttonStyle(.kitPress)
        .nirSwipe(leading: v.isConfirmed ? nil : SwipeAct(icon: "pencil", label: "common.edit") { editing = v },
                  trailing: v.isConfirmed ? nil : SwipeAct(icon: "trash", label: "vax.delete", tint: NirColor.alert) { confirmDelete = v })
    }
}

struct VaccinationSheet: View {
    let vm: VaccinationsVM
    let existing: Vaccination?
    @Environment(\.dismiss) private var dismiss
    @State private var vaccine = ""
    @State private var dose = ""
    @State private var date = Day.latestGiven
    @State private var provider = ""
    @State private var batch = ""
    @State private var error: String?
    @State private var started = false

    private var valid: Bool { vaccine.trimmingCharacters(in: .whitespaces).count >= 2 && (dose.isEmpty || (Int(dose).map { (1...20).contains($0) } ?? false)) }

    var body: some View {
        NirSheet(title: existing == nil ? "vax.add" : "vax.edit") {
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                Field(label: "vax.vaccine", text: $vaccine, id: "vax-name")
                Field(label: "vax.dose", text: $dose, mono: true, keyboard: .numberPad, id: "vax-dose")
                VStack(alignment: .leading, spacing: 8) {
                    Text("vax.date").font(.ui(13.5, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                    DatePicker("", selection: $date, in: ...Day.latestGiven, displayedComponents: .date).labelsHidden().environment(\.locale, L.locale).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                Field(label: "vax.provider", text: $provider)
                Field(label: "vax.batch", text: $batch, mono: true)
                if existing == nil { StateChip(.draft) }
                if let error { Notice(verbatim: error, severity: .info) }
                Button { Task { await save() } } label: { Text("common.save").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).disabled(!valid || vm.busy).accessibilityIdentifier("vax-save")
                if let existing { Button(role: .destructive) { Task { await vm.delete(existing); dismiss() } } label: { Text("vax.delete").frame(maxWidth: .infinity) }.buttonStyle(.kit(.destructive, fullWidth: true)) }
            }
        }
        .onAppear {
            guard !started, let v = existing else { return }; started = true
            vaccine = v.vaccine; dose = v.doseNumber.map(String.init) ?? ""; date = v.date ?? Date(); provider = v.provider ?? ""; batch = v.batch ?? ""
        }
    }

    private func save() async {
        do { try await vm.save(id: existing?.id, vaccine: vaccine, dose: Int(dose), date: date, provider: provider, batch: batch); dismiss() }
        catch { self.error = error.careText }
    }
}
