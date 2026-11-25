import SwiftUI

struct AccessGrantRow: Decodable, Identifiable { let id: String; let who: String?; let scopes: [String]; let how: String; let until: Date; let ended: Date?; let active: Bool; let emergency: Bool }
struct AccessEventRow: Decodable, Identifiable { let when: Date; let who: String; let verb: String; let allowed: Bool; var id: String { "\(when.timeIntervalSince1970)-\(who)-\(verb)" } }
struct AccessLog: Decodable { let grants: [AccessGrantRow]; let events: [AccessEventRow] }
struct VisitSummaryRow: Decodable, Identifiable { let id: String; let number: String?; let lines: [String]; let machineTranslated: Bool; let createdAt: Date }
struct NomineeRow: Decodable { let name: String; let relation: String; let contact: String }
struct NomineeBody: Encodable { let name: String; let relation: String; let contact: String }
struct ErasureBody: Encodable { let reason: String? }
struct ErasureRow: Decodable, Identifiable { let id: String; let status: String }

@Observable @MainActor
final class PrivacyVM {
    var access: AccessLog?
    var visits: [VisitSummaryRow] = []
    var name = ""; var relation = ""; var contact = ""
    var erasure: [ErasureRow] = []
    var exportURL: URL?
    var message: String?
    var error: String?
    var busy = false

    func load() async {
        error = nil
        do {
            async let a: AccessLog = APIClient.shared.get("/api/patients/me/access-log")
            async let v: [VisitSummaryRow] = APIClient.shared.get("/api/patients/me/visit-summaries")
            async let e: [ErasureRow] = APIClient.shared.get("/api/patients/me/erasure-requests")
            (access, visits, erasure) = try await (a, v, e)
            if let n: NomineeRow = try? await APIClient.shared.get("/api/patients/me/nominee") { name = n.name; relation = n.relation; contact = n.contact }
        } catch { self.error = Self.text(error) }
    }

    static func text(_ e: Error) -> String { (e as? APIError).map { L.error($0.code, fallback: $0.message) } ?? e.localizedDescription }

    func saveNominee() async {
        busy = true; defer { busy = false }
        do { let _: NomineeRow = try await APIClient.shared.call("PUT", "/api/patients/me/nominee", body: NomineeBody(name: name, relation: relation, contact: contact)); message = L.t("privacy.saved") }
        catch { self.error = Self.text(error) }
    }

    func prepareExport() async {
        busy = true; defer { busy = false }
        do {
            let raw = try await APIClient.shared.bytes("/api/patients/me/export")
            let data = (try JSONSerialization.jsonObject(with: raw) as? [String: Any])?["data"] ?? [:]
            let out = try JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys])
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("niramaya-my-data.json")
            try out.write(to: url, options: .completeFileProtection)
            exportURL = url
        } catch { self.error = Self.text(error) }
    }

    func requestErasure() async {
        busy = true; defer { busy = false }
        do { let _: ErasureRow = try await APIClient.shared.post("/api/patients/me/erasure-requests", ErasureBody(reason: nil)); message = L.t("privacy.erase_sent"); await load() }
        catch { self.error = Self.text(error) }
    }
}

struct PrivacyView: View {
    @State private var vm = PrivacyVM()
    @State private var confirmErase = false

    var body: some View {
        ScreenScroll {
            if let e = vm.error { ErrorBanner(message: e) { Task { await vm.load() } } }
            if let m = vm.message { Text(m).font(.footnote).foregroundStyle(Color.neemDark).accessibilityIdentifier("privacy-message") }
            Card(title: "privacy.access") {
                if let a = vm.access {
                    let shown = a.grants.filter { $0.active || $0.emergency }
                    if shown.isEmpty { Text("privacy.none").foregroundStyle(Color.muted) }
                    ForEach(shown) { g in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(g.who ?? "-").font(.body.weight(.semibold)); if g.emergency { Badge(text: L.t("privacy.emergency"), tone: .danger) } }
                            Text(g.scopes.joined(separator: ", ")).font(.caption).foregroundStyle(Color.muted)
                            Text(g.active ? L.t("privacy.until", g.until.formatted(date: .abbreviated, time: .shortened)) : L.t("privacy.ended")).font(.caption).foregroundStyle(Color.muted)
                        }
                    }
                } else { ProgressView() }
                Text("privacy.note").font(.caption).foregroundStyle(Color.muted)
            }
            Card(title: "privacy.activity") {
                if let a = vm.access, !a.events.isEmpty {
                    ForEach(a.events.prefix(8)) { e in
                        HStack(alignment: .top) {
                            Text(e.when.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Color.muted).frame(width: 110, alignment: .leading)
                            Text("\(e.who) \(L.t(e.verb == "changed" ? "privacy.changed" : "privacy.viewed"))").font(.subheadline)
                        }
                    }
                } else { Text("common.none").foregroundStyle(Color.muted) }
            }
            Card(title: "visit.title") {
                if vm.visits.isEmpty { Text("visit.none").foregroundStyle(Color.muted) }
                ForEach(vm.visits.prefix(2)) { v in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(v.number ?? "") · \(v.createdAt.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(Color.muted)
                        ForEach(v.lines, id: \.self) { Text("• \($0)").font(.subheadline) }
                        if v.machineTranslated { Text("visit.machine").font(.caption).italic().foregroundStyle(Color.muted) }
                    }.padding(.vertical, 2)
                }
            }
            Card(title: "privacy.nominee") {
                Text("privacy.nominee_hint").font(.caption).foregroundStyle(Color.muted)
                TextField(L.t("privacy.name"), text: $vm.name).textFieldStyle(.roundedBorder).accessibilityIdentifier("nominee-name")
                TextField(L.t("privacy.relation"), text: $vm.relation).textFieldStyle(.roundedBorder)
                TextField(L.t("privacy.contact"), text: $vm.contact).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never)
                Button("privacy.save") { Task { await vm.saveNominee() } }.disabled(vm.busy || vm.name.count < 2 || vm.relation.count < 2 || vm.contact.count < 5).accessibilityIdentifier("nominee-save")
            }
            Card(title: "privacy.your_data") {
                Text("privacy.export_hint").font(.caption).foregroundStyle(Color.muted)
                if let url = vm.exportURL { ShareLink(item: url) { Label("privacy.share", systemImage: "square.and.arrow.up") } }
                else { Button("privacy.export") { Task { await vm.prepareExport() } }.disabled(vm.busy).accessibilityIdentifier("privacy-export") }
                Divider()
                Text("privacy.erase_hint").font(.caption).foregroundStyle(Color.muted)
                if vm.erasure.contains(where: { $0.status == "open" }) { Badge(text: L.t("privacy.erase_open"), tone: .draft) }
                else { Button("privacy.erase", role: .destructive) { confirmErase = true }.disabled(vm.busy).accessibilityIdentifier("privacy-erase") }
            }
        }
        .navigationTitle(Text("privacy.title"))
        .task { await vm.load() }
        .confirmationDialog(Text("privacy.erase"), isPresented: $confirmErase, titleVisibility: .visible) {
            Button("privacy.erase_confirm", role: .destructive) { Task { await vm.requestErasure() } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("privacy.erase_hint") }
    }
}
