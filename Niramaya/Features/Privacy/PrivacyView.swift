import SwiftUI

struct AccessGrantRow: Decodable, Identifiable { let id: String; let who: String?; let scopes: [String]; let how: String; let until: Date; let ended: Date?; let active: Bool; let emergency: Bool }
struct AccessEventRow: Decodable, Identifiable { let when: Date; let who: String; let verb: String; let allowed: Bool; var id: String { "\(when.timeIntervalSince1970)-\(who)-\(verb)" } }
struct AccessLog: Decodable { let grants: [AccessGrantRow]; let events: [AccessEventRow] }
struct NomineeRow: Decodable { let name: String; let relation: String; let contact: String }
struct NomineeBody: Encodable { let name: String; let relation: String; let contact: String }
struct ErasureBody: Encodable { let reason: String? }
struct ErasureRow: Decodable, Identifiable { let id: String; let status: String }

@Observable @MainActor
final class PrivacyVM {
    var access: AccessLog?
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
            async let e: [ErasureRow] = APIClient.shared.get("/api/patients/me/erasure-requests")
            (access, erasure) = try await (a, e)
            if let n: NomineeRow = try? await APIClient.shared.get("/api/patients/me/nominee") { name = n.name; relation = n.relation; contact = n.contact }
        } catch { self.error = Self.text(error) }
    }

    static func text(_ e: Error) -> String { (e as? APIError).map { L.error($0.code, fallback: $0.message) } ?? e.localizedDescription }

    func saveNominee() async {
        busy = true; defer { busy = false }
        do { let _: NomineeRow = try await APIClient.shared.call("PUT", "/api/patients/me/nominee", body: NomineeBody(name: name, relation: relation, contact: contact)); Haptic.success(); message = L.t("privacy.saved") }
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
        do { let _: ErasureRow = try await APIClient.shared.post("/api/patients/me/erasure-requests", ErasureBody(reason: nil)); Haptic.success(); message = L.t("privacy.erase_sent"); await load() }
        catch { self.error = Self.text(error) }
    }
}

struct PrivacyView: View {
    @State private var vm = PrivacyVM()
    @State private var confirmExport = false
    @State private var confirmErase = false
    @State private var typed = ""
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        ScreenScroll(spacing: 16) {
            KitPageTitle("privacy.title", meta: L.t("privacy.sub"))
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
            if let m = vm.message { Notice(verbatim: m, severity: .info).accessibilityIdentifier("privacy-message") }

            KitSectionHead("privacy.activity")
            if let a = vm.access, !a.events.isEmpty {
                RowGroup {
                    ForEach(a.events.prefix(8)) { e in
                        Row(icon: e.verb == "changed" ? "pencil" : "eye", title: Text(verbatim: e.who), subtitle: Text(verbatim: "\(L.t(e.verb == "changed" ? "privacy.changed" : "privacy.viewed")), \(e.when.formatted(date: .abbreviated, time: .shortened))"))
                    }
                }
            } else if vm.access == nil { ProgressView().frame(maxWidth: .infinity) }
            else { KitPanel { EmptyState("privacy.none_looked") } }

            KitSectionHead("privacy.access")
            if let a = vm.access {
                let shown = a.grants.filter { $0.active || $0.emergency }
                if shown.isEmpty { KitPanel { EmptyState("privacy.none") } }
                ForEach(shown) { g in
                    Card {
                        HStack {
                            Text(verbatim: g.who ?? "-").font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink)
                            Spacer()
                            if g.emergency { SeverityChip(severity: .stop) }
                        }
                        Text(verbatim: g.scopes.map { L.t("scope.\($0)") }.joined(separator: ", ")).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                        Text(g.active ? L.t("privacy.until", g.until.formatted(date: .abbreviated, time: .shortened)) : L.t("privacy.ended")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        if g.active {
                            Button(role: .destructive) { Haptic.rigid(); Task { await revoke(g) } } label: { Text("share.revoke") }.buttonStyle(.kit(.destructive, fullWidth: true))
                        }
                    }
                }
            }
            Text("privacy.note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)

            KitSectionHead("privacy.nominee")
            Card {
                Text("privacy.nominee_hint").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                Field(label: "privacy.name", text: $vm.name, id: "nominee-name")
                Field(label: "privacy.relation", text: $vm.relation)
                Field(label: "privacy.contact", text: $vm.contact, keyboard: .emailAddress)
                Button { Task { await vm.saveNominee() } } label: { Text("privacy.save") }.buttonStyle(.kit(.primary, fullWidth: true))
                    .disabled(vm.busy || vm.name.count < 2 || vm.relation.count < 2 || vm.contact.count < 5).accessibilityIdentifier("nominee-save")
            }

            KitSectionHead("privacy.your_data")
            Card {
                Text("privacy.export_hint").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                if let url = vm.exportURL { ShareLink(item: url) { Label("privacy.share", systemImage: "square.and.arrow.up") }.buttonStyle(.kit(.primary, fullWidth: true)) }
                else { Button { confirmExport = true } label: { Text("privacy.export") }.buttonStyle(.kit(.secondary, fullWidth: true)).disabled(vm.busy).accessibilityIdentifier("privacy-export") }
            }

            Card {
                Text("privacy.erase_hint").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                if vm.erasure.contains(where: { $0.status == "open" }) { StateChip(.draft, "privacy.erase_open") }
                else { Button(role: .destructive) { typed = ""; confirmErase = true } label: { Text("privacy.erase") }.buttonStyle(.kit(.destructive, fullWidth: true)).disabled(vm.busy).accessibilityIdentifier("privacy-erase") }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
        .alert(Text("privacy.export.confirm"), isPresented: $confirmExport) {
            Button("privacy.export") { Task { await vm.prepareExport() } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("privacy.export.note") }
        .alert(Text("privacy.erase.confirm"), isPresented: $confirmErase) {
            TextField(L.t("privacy.erase.word"), text: $typed).textInputAutocapitalization(.characters)
            Button("privacy.erase_confirm", role: .destructive) { if typed.uppercased() == L.t("privacy.erase.word").uppercased() { Task { await vm.requestErasure() } } else { toasts.say(L.t("privacy.erase.mismatch")) } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("privacy.erase.note") }
    }

    private func revoke(_ g: AccessGrantRow) async {
        do { try await APIClient.shared.fire("DELETE", "/api/patients/me/access-grants/\(g.id)", body: Optional<Empty>.none); toasts.say(L.t("share.revoked")); await vm.load() }
        catch { vm.error = PrivacyVM.text(error) }
    }
}
