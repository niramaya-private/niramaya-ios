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
            PageHeader("privacy.title", subtitle: "privacy.sub", icon: "lock.shield")
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
            if let m = vm.message { Notice(verbatim: m, severity: .info).accessibilityIdentifier("privacy-message") }

            if let a = vm.access {
                let shown = a.grants.filter { $0.active || $0.emergency }
                SummaryHero(headline: shown.isEmpty ? L.t("privacy.hero.none") : L.t("privacy.hero.count", shown.filter(\.active).count), caption: L.t("privacy.hero.sub"), icon: "lock.shield")
                PageSection(title: "privacy.access", caption: shown.isEmpty ? nil : "\(shown.count)", index: 2) {
                    if shown.isEmpty { EmptyState("privacy.none").padding(.vertical, 8) }
                    ForEach(shown) { g in
                        VStack(alignment: .leading, spacing: 4) {
                            RichRow(icon: g.emergency ? "cross.case" : "person.text.rectangle", title: Text(verbatim: g.who ?? "-"),
                                    subtitle: Text(verbatim: sentenceCase(g.scopes.map { L.t("scope.\($0)") }.joined(separator: ", "))), chevron: false, trailingBelow: false) {
                                if g.emergency { SeverityChip(severity: .stop) }
                            }
                            Text(g.active ? L.t("privacy.until", g.until.formatted(date: .abbreviated, time: .shortened)) : L.t("privacy.ended")).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).padding(.leading, 52)
                            if g.active {
                                Button(role: .destructive) { Haptic.rigid(); Task { await revoke(g) } } label: { Text("share.revoke").frame(minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                                    .buttonStyle(.kitPress).foregroundStyle(NirColor.alert).padding(.leading, 52).accessibilityLabel(Text(verbatim: L.t("privacy.revoke_named", g.who ?? "-")))
                            }
                        }
                        .padding(.bottom, 4)
                        .nirSwipe(trailing: g.active ? SwipeAct(icon: "xmark.circle", label: "share.revoke", tint: NirColor.alert) { Haptic.rigid(); Task { await revoke(g) } } : nil)
                    }
                }
                PageSection(title: "privacy.activity", index: 3) {
                    if a.events.isEmpty { EmptyState("privacy.none_looked").padding(.vertical, 8) }
                    ForEach(a.events.prefix(8)) { e in
                        RichRow(icon: e.verb == "changed" ? "pencil" : "eye", title: Text(verbatim: e.who), subtitle: Text(verbatim: eventText(e)), chevron: false)
                    }
                }
            } else if vm.error == nil { SkeletonList(rows: 3) }

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader("privacy.nominee")
                VStack(alignment: .leading, spacing: 12) {
                    Field(label: "privacy.name", text: $vm.name, id: "nominee-name")
                    Field(label: "privacy.relation", text: $vm.relation)
                    Field(label: "privacy.contact", text: $vm.contact, keyboard: .emailAddress)
                    Button { Task { await vm.saveNominee() } } label: { Text("privacy.save") }.buttonStyle(.kit(.primary, fullWidth: true))
                        .disabled(vm.busy || vm.name.count < 2 || vm.relation.count < 2 || vm.contact.count < 5).accessibilityIdentifier("nominee-save")
                }
                .padding(KitLayout.panelPadding).frame(maxWidth: .infinity, alignment: .leading).nirLayered()
            }.nirEntrance(4)

            PageSection(title: "privacy.your_data", index: 5) {
                NavigationLink { DataExportView() } label: { RichRow(icon: "arrow.down.circle", title: Text("export.title")) }.buttonStyle(.kitPress).accessibilityIdentifier("privacy-export")
                NavigationLink { ErasureView() } label: { RichRow(icon: "trash", title: Text("erase.title")) }.buttonStyle(.kitPress).foregroundStyle(NirColor.alert).accessibilityIdentifier("privacy-erase")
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
