import SwiftUI

struct AccessGrantRow: Decodable, Identifiable { let id: String; let who: String?; let scopes: [String]; let how: String; let until: Date; let ended: Date?; let active: Bool; let emergency: Bool }
struct AccessEventRow: Decodable, Identifiable { let when: Date; let who: String; let verb: String; let kind: String?; let allowed: Bool; var id: String { "\(when.timeIntervalSince1970)-\(who)-\(verb)" } }
struct AccessLog: Decodable { let grants: [AccessGrantRow]; let events: [AccessEventRow] }
struct NomineeRow: Decodable { let name: String; let relation: String; let contact: String }
struct NomineeBody: Encodable { let name: String; let relation: String; let contact: String }

@Observable @MainActor
final class PrivacyVM {
    var access: AccessLog?
    var name = ""; var relation = ""; var contact = ""
    var message: String?
    var error: String?
    var busy = false

    func load() async {
        error = nil
        do {
            access = try await APIClient.shared.get("/api/patients/me/access-log", as: AccessLog.self)
            if let n: NomineeRow = try? await APIClient.shared.get("/api/patients/me/nominee") { name = n.name; relation = n.relation; contact = n.contact }
        } catch { self.error = Self.text(error) }
    }

    static func text(_ e: Error) -> String { (e as? APIError).map { L.error($0.code, fallback: $0.message) } ?? e.localizedDescription }

    func saveNominee() async {
        busy = true; defer { busy = false }
        do { let _: NomineeRow = try await APIClient.shared.call("PUT", "/api/patients/me/nominee", body: NomineeBody(name: name, relation: relation, contact: contact)); Haptic.success(); message = L.t("privacy.saved") }
        catch { self.error = Self.text(error) }
    }

}

struct PrivacyView: View {
    @State private var vm = PrivacyVM()
    @Environment(ToastCenter.self) private var toasts

    private func eventText(_ e: AccessEventRow) -> String {
        let when = e.when.formatted(date: .abbreviated, time: .shortened)
        switch e.kind {
        case "qr_scan": return "\(L.t("privacy.qr_scan")), \(when)"
        case "document_capture": return "\(L.t("privacy.document_capture")), \(when)"
        default: return "\(L.t(e.verb == "changed" ? "privacy.changed" : "privacy.viewed")), \(when)"
        }
    }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("privacy.title")
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
            if let m = vm.message { Notice(verbatim: m, severity: .info).accessibilityIdentifier("privacy-message") }

            if let a = vm.access {
                let shown = a.grants.filter { $0.active || $0.emergency }
                NirGroup(header: "privacy.access") {
                    if shown.isEmpty { EmptyState("privacy.none").padding(.vertical, 8) }
                    ForEach(shown) { g in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(verbatim: g.who ?? "-").font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                if g.emergency { SeverityChip(severity: .stop) }
                            }
                            Text(verbatim: sentenceCase(g.scopes.map { L.t("scope.\($0)") }.joined(separator: ", "))).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                            Text(g.active ? L.t("privacy.until", g.until.formatted(date: .abbreviated, time: .shortened)) : L.t("privacy.ended")).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                            if g.active {
                                Button(role: .destructive) { Haptic.rigid(); Task { await revoke(g) } } label: { Text("share.revoke").frame(minHeight: 44, alignment: .leading) }
                                    .buttonStyle(.plain).foregroundStyle(NirColor.alert)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                    }
                }
                NirGroup(header: "privacy.activity") {
                    if a.events.isEmpty { EmptyState("privacy.none_looked").padding(.vertical, 8) }
                    ForEach(a.events.prefix(8)) { e in
                        Row(icon: e.verb == "changed" ? "pencil" : (e.kind == nil ? "eye" : "display"), title: Text(verbatim: e.who), subtitle: Text(verbatim: eventText(e)))
                    }
                }
            } else if vm.error == nil { SkeletonList(rows: 3) }

            NirGroup(header: "privacy.nominee") {
                VStack(alignment: .leading, spacing: 12) {
                    Field(label: "privacy.name", text: $vm.name, id: "nominee-name")
                    Field(label: "privacy.relation", text: $vm.relation)
                    Field(label: "privacy.contact", text: $vm.contact, keyboard: .emailAddress)
                    Button { Task { await vm.saveNominee() } } label: { Text("privacy.save") }.buttonStyle(.kit(.primary, fullWidth: true))
                        .disabled(vm.busy || vm.name.count < 2 || vm.relation.count < 2 || vm.contact.count < 5).accessibilityIdentifier("nominee-save")
                }
                .padding(.vertical, 14)
            }

            NirGroup(header: "privacy.your_data") {
                NavigationLink { DataExportView() } label: { ListRow(icon: "arrow.down.circle", title: Text("export.title")) }.buttonStyle(.plain).accessibilityIdentifier("privacy-export")
                NavigationLink { ErasureView() } label: { ListRow(icon: "trash", title: Text("erase.title")) }.buttonStyle(.plain).foregroundStyle(NirColor.alert).accessibilityIdentifier("privacy-erase")
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
    }

    private func revoke(_ g: AccessGrantRow) async {
        do { try await APIClient.shared.fire("DELETE", "/api/patients/me/access-grants/\(g.id)", body: Optional<Empty>.none); toasts.say(L.t("share.revoked")); await vm.load() }
        catch { vm.error = PrivacyVM.text(error) }
    }
}
