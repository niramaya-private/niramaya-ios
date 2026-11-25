import SwiftUI
import UniformTypeIdentifiers

@Observable @MainActor
final class RecordsVM {
    var plan: [CareItem] = []; var allergies: [Allergy] = []; var conditions: [Condition] = []; var meds: [Medication] = []; var labs: [Lab] = []; var docs: [Doc] = []
    var error: String?

    func load() async {
        error = nil
        do {
            async let a: [Allergy] = APIClient.shared.get("/api/patients/me/allergies")
            async let c: [Condition] = APIClient.shared.get("/api/patients/me/conditions")
            async let m: [Medication] = APIClient.shared.get("/api/patients/me/medications")
            async let l: [Lab] = APIClient.shared.get("/api/patients/me/labs")
            async let d: [Doc] = APIClient.shared.get("/api/patients/me/documents")
            async let cp: CarePlan = APIClient.shared.get("/api/patients/me/care-plan")
            (allergies, conditions, meds, labs, docs) = try await (a, c, m, l, d)
            plan = (try? await cp.items) ?? []
        } catch { self.error = error.localizedDescription }
    }

    func upload(_ url: URL) async {
        do {
            let got = url.startAccessingSecurityScopedResource(); defer { if got { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            let _: Doc = try await APIClient.shared.multipart("/api/patients/me/documents", file: ("file", url.lastPathComponent, mime, data))
            await load()
        } catch { self.error = error.localizedDescription }
    }

    func markDone(_ i: CareItem) async {
        do { try await APIClient.shared.fire("PATCH", "/api/care-items/\(i.id)", body: ["status": "done"]); await load() } catch { self.error = error.localizedDescription }
    }

    func stop(_ m: Medication) async {
        do { try await APIClient.shared.fire("POST", "/api/patients/me/medications/\(m.id)/stop", body: Optional<Empty>.none); await load() } catch { self.error = error.localizedDescription }
    }
}

struct RecordsView: View {
    @State private var vm = RecordsVM()
    @State private var addKind: AddKind?
    @State private var importing = false
    @State private var showRx = Launch.value("-open")?.hasPrefix("rx") == true
    @State private var showPrivacy = Launch.value("-open") == "privacy"

    enum AddKind: String, Identifiable { case allergy, condition, medicine; var id: String { rawValue } }

    var body: some View {
        ScreenScroll {
            if let e = vm.error { ErrorBanner(message: e) { Task { await vm.load() } } }
            NavigationLink { PrescriptionsView() } label: {
                Card { HStack { Label("records.prescriptions", systemImage: "doc.richtext"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Color.muted) } }
            }.buttonStyle(.plain).accessibilityIdentifier("open-prescriptions")
            NavigationLink { PrivacyView() } label: {
                Card { HStack { Label("records.privacy", systemImage: "lock.shield"); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Color.muted) } }
            }.buttonStyle(.plain).accessibilityIdentifier("open-privacy")
            Card(title: "care.title") {
                if vm.plan.isEmpty { Text("care.none").foregroundStyle(Color.muted) }
                ForEach(vm.plan) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Badge(text: L.t("care.kind.\(i.kind)"))
                            Badge(text: L.t("care.status.\(i.status)"), tone: i.status == "done" ? .ok : i.status == "received" ? .draft : .neutral)
                        }
                        if i.kind != "follow_up" { Text(i.text).font(.body.weight(.semibold)) }
                        if let due = i.dueOn, i.status == "pending" { Text(L.t("care.due", due.formatted(date: .abbreviated, time: .omitted))).font(.caption).foregroundStyle(Color.muted) }
                        if i.kind != "test" && i.status == "pending" { Button("care.mark_done") { Task { await vm.markDone(i) } }.font(.caption).buttonStyle(.borderless) }
                    }.padding(.vertical, 2)
                }
                Text("care.note").font(.caption).foregroundStyle(Color.muted)
            }
            Card(title: "records.medicines") {
                if vm.meds.isEmpty { Text("common.none").foregroundStyle(Color.muted) }
                ForEach(vm.meds) { m in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(m.name) \(m.doseText)").font(.body.weight(.semibold))
                            Text(m.times.joined(separator: ", ")).font(.caption).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        if m.status == "active" { Button("records.stop") { Task { await vm.stop(m) } }.font(.caption) } else { Badge(text: L.t("records.stopped")) }
                        if m.source == "doctor" { Badge(text: L.t("records.by_doctor"), tone: .ok) }
                    }.buttonStyle(.borderless)
                }
                Button("records.add_medicine") { addKind = .medicine }
            }
            Card(title: "records.allergies") {
                if vm.allergies.isEmpty { Text("common.none").foregroundStyle(Color.muted) }
                ForEach(vm.allergies) { a in
                    HStack { Text(a.substance).font(.body.weight(.semibold)); if let r = a.reaction { Text(r).foregroundStyle(Color.muted) }; Spacer()
                        if a.severity == "severe" { Badge(text: L.t("severity.severe"), tone: .danger) } }
                }
                Button("records.add_allergy") { addKind = .allergy }
            }
            Card(title: "records.conditions") {
                if vm.conditions.isEmpty { Text("common.none").foregroundStyle(Color.muted) }
                ForEach(vm.conditions) { c in HStack { Text(c.name); Spacer(); Badge(text: L.t("status.\(c.status)")) } }
                Button("records.add_condition") { addKind = .condition }
            }
            Card(title: "records.labs") {
                if vm.labs.isEmpty { Text("common.none").foregroundStyle(Color.muted) }
                ForEach(vm.labs) { l in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(l.analyte).font(.body.weight(.semibold))
                            Text("\(l.value.formatted()) \(l.unit ?? "")").font(.subheadline)
                        }
                        Spacer()
                        Badge(text: L.t("flag.\(l.flag)"), tone: l.flag == "normal" ? .ok : (l.flag == "unknown" ? .unknown : .draft))
                        StateBadge(state: l.status == "confirmed" ? "confirmed" : "draft")
                    }
                }
                if vm.labs.contains(where: { $0.status != "confirmed" }) { Text("records.labs_draft_note").font(.caption).foregroundStyle(Color.draft) }
            }
            Card(title: "records.documents") {
                if vm.docs.isEmpty { Text("common.none").foregroundStyle(Color.muted) }
                ForEach(vm.docs) { d in
                    HStack { VStack(alignment: .leading) { Text(d.filename); if let n = d.note { Text(n).font(.caption).foregroundStyle(Color.muted) } }; Spacer()
                        Badge(text: L.t("doc.\(d.status)"), tone: d.status == "failed" ? .danger : (d.status == "processed" ? .ok : .draft)) }
                }
                Button("records.add_document") { importing = true }
            }
        }
        .navigationTitle("tab.records")
        .task { await vm.load() }
        .refreshable { await vm.load() }
        .navigationDestination(isPresented: $showRx) { PrescriptionsView() }
        .navigationDestination(isPresented: $showPrivacy) { PrivacyView() }
        .sheet(item: $addKind) { k in AddRecordSheet(kind: k) { await vm.load() } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .jpeg, .png, .plainText]) { r in
            if case .success(let u) = r { Task { await vm.upload(u) } }
        }
    }
}

struct AddRecordSheet: View {
    let kind: RecordsView.AddKind
    var done: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var detail = ""
    @State private var severity = "moderate"
    @State private var dose = ""
    @State private var perDay = 1
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                if let error { ErrorBanner(message: error) }
                TextField(kind == .medicine ? "add.medicine_name" : (kind == .allergy ? "add.allergy_name" : "add.condition_name"), text: $name)
                switch kind {
                case .allergy:
                    TextField("add.reaction", text: $detail)
                    Picker("add.severity", selection: $severity) { ForEach(["mild", "moderate", "severe"], id: \.self) { Text(L.t("severity.\($0)")).tag($0) } }
                case .medicine:
                    TextField("add.dose", text: $dose)
                    Picker("add.per_day", selection: $perDay) { ForEach(1...4, id: \.self) { Text("\($0)").tag($0) } }
                case .condition: EmptyView()
                }
            }
            .navigationTitle(kind == .medicine ? "records.add_medicine" : (kind == .allergy ? "records.add_allergy" : "records.add_condition"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("common.cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("common.save") { Task { await save() } }.disabled(busy || name.trimmingCharacters(in: .whitespaces).count < 2 || (kind == .medicine && dose.isEmpty)) }
            }
        }
    }

    private func save() async {
        busy = true; defer { busy = false }
        let times = [["08:00"], ["08:00", "20:00"], ["08:00", "14:00", "20:00"], ["07:00", "12:00", "17:00", "22:00"]][perDay - 1]
        do {
            switch kind {
            case .allergy: try await APIClient.shared.fire("POST", "/api/patients/me/allergies", body: ["substance": name, "reaction": detail.isEmpty ? nil : detail, "severity": severity] as [String: String?])
            case .condition: try await APIClient.shared.fire("POST", "/api/patients/me/conditions", body: ["name": name])
            case .medicine: try await APIClient.shared.fire("POST", "/api/patients/me/medications", body: MedBody(name: name, dose_text: dose, times: times))
            }
            await done(); dismiss()
        } catch { self.error = error.localizedDescription }
    }
    private struct MedBody: Encodable { let name: String; let dose_text: String; let times: [String] }
}
