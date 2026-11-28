import SwiftUI

struct EmergencyCardView: View {
    @Environment(AppState.self) private var app
    @State private var vm = EmergencyCardVM()
    @State private var editing = false
    @State private var confirmRevoke = false
    @State private var confirmClear = false

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("ec.title")
            if let at = vm.savedAt, vm.fromCache || app.offline { Notice(verbatim: L.t("ec.saved_at", Day.dateTime(at)), severity: .info) }
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load(offline: app.offline) } } }
            if !vm.loaded && vm.card == nil { SkeletonList(rows: 3) }
            if let c = vm.card { content(c) }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await vm.load(offline: app.offline) }
        .refreshable { await vm.load(offline: app.offline) }
        .sheet(isPresented: $editing) { ECEditSheet(vm: vm) }
        .confirmationDialog(Text("ec.link.revoke.confirm"), isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("ec.link.revoke", role: .destructive) { Task { await vm.revokeLink() } }
            Button("common.cancel", role: .cancel) {}
        }
        .confirmationDialog(Text("ec.contact.remove.confirm"), isPresented: $confirmClear, titleVisibility: .visible) {
            Button("ec.contact.remove", role: .destructive) { Task { await vm.clearContact() } }
            Button("common.cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private func content(_ c: EmergencyCardData) -> some View {
        NirGroup { NirFigure(value: c.bloodGroup, caption: "ec.blood_group", scale: .hero).padding(.vertical, 14) }
        NirGroup(header: "ec.allergies") {
            if !c.knowsAllergies { FactRow(label: "state.unknown", value: nil) }
            else { ForEach(c.allergies, id: \.self) { a in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: a.substance).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    let d = [a.reaction, a.severity].compactMap { $0 }.joined(separator: " \u{00B7} ")
                    if !d.isEmpty { Text(verbatim: d).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10).frame(minHeight: 44)
            } }
        }
        NirGroup(header: "ec.conditions") {
            if !c.knowsConditions { FactRow(label: "state.unknown", value: nil) }
            else { ForEach(c.conditions, id: \.self) { k in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: k.name).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    if let s = Fmt.isoDay(k.since) { Text(verbatim: L.t("ec.since", s)).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10).frame(minHeight: 44)
            } }
        }
        NirGroup(header: "ec.medicines") {
            if !c.knowsMedicines { FactRow(label: "state.unknown", value: nil) }
            else { ForEach(c.medicines, id: \.self) { m in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: [m.name, m.doseText].compactMap { $0 }.joined(separator: " ")).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    if let t = m.times, !t.isEmpty { Text(verbatim: t.joined(separator: "  ")).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10).frame(minHeight: 44)
            } }
        }
        NirGroup(header: "ec.contact") {
            if let k = c.emergencyContact {
                FactRow(label: "ec.contact.name", value: k.name)
                if let tel = URL(string: "tel:" + k.phone.filter { $0.isNumber || $0 == "+" }) {
                    Link(destination: tel) { FactRow(label: "ec.contact.phone", value: k.phone, mono: true).frame(minHeight: 44) }.buttonStyle(.plain)
                } else { FactRow(label: "ec.contact.phone", value: k.phone, mono: true) }
            } else { FactRow(label: "state.unknown", value: nil) }
            Button { editing = true } label: { Text(c.emergencyContact == nil ? "ec.contact.add" : "ec.contact.edit").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                .buttonStyle(.plain).foregroundStyle(NirColor.accent).disabled(app.offline).accessibilityIdentifier("ec-edit")
            if c.emergencyContact != nil {
                Button(role: .destructive) { confirmClear = true } label: { Text("ec.contact.remove").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.alert).disabled(app.offline || vm.busy)
            }
        }
        linkSection(c)
    }

    @ViewBuilder private func linkSection(_ c: EmergencyCardData) -> some View {
        let on = c.publicLink?.enabled == true
        NirGroup(header: "ec.link") {
            ListRow(title: Text("ec.link.public"), leading: { EmptyView() }, trailing: {
                Toggle("", isOn: Binding(get: { on }, set: { want in
                    if want { Task { await vm.turnOnLink() } } else { confirmRevoke = true }
                })).labelsHidden().tint(NirColor.accent).disabled(app.offline || vm.busy).accessibilityLabel(Text("ec.link.public")).accessibilityIdentifier("ec-link-toggle")
            })
            if on {
                if let url = vm.linkURL {
                    VStack(spacing: 12) {
                        QRImage(text: url).frame(width: 220, height: 220).padding(12).background(Color.white, in: RoundedRectangle(cornerRadius: NirRadius.tile, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NirRadius.tile, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
                            .accessibilityLabel(Text("ec.link.qr"))
                        Text(verbatim: url).font(.figure(12, relativeTo: .caption)).foregroundStyle(NirColor.dim2).textSelection(.enabled).multilineTextAlignment(.center)
                        if let u = URL(string: url) { ShareLink(item: u) { Label("ec.link.share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.kit(.secondary, fullWidth: true)) }
                    }.frame(maxWidth: .infinity).padding(.vertical, 12)
                } else {
                    Button { Task { await vm.turnOnLink() } } label: { Text("ec.link.renew").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                        .buttonStyle(.plain).foregroundStyle(NirColor.accent).disabled(app.offline || vm.busy)
                }
                FactRow(label: "ec.link.views", value: c.publicLink?.views30d.map { "\($0)" })
                Button(role: .destructive) { confirmRevoke = true } label: { Text("ec.link.revoke").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.alert).disabled(app.offline || vm.busy)
            }
        }
    }
}

struct ECEditSheet: View {
    let vm: EmergencyCardVM
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var phone = ""
    @State private var blood: String?
    @State private var started = false

    private var valid: Bool { name.trimmingCharacters(in: .whitespaces).count >= 2 && phone.trimmingCharacters(in: .whitespaces).count >= 7 }

    var body: some View {
        NirSheet(title: "ec.edit.title") {
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                Field(label: "ec.contact.name", text: $name, id: "ec-name")
                Field(label: "ec.contact.phone", text: $phone, mono: true, keyboard: .phonePad, id: "ec-phone")
                VStack(alignment: .leading, spacing: 8) {
                    Text("ec.blood_group").font(.ui(13.5, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                        ForEach(EmergencyCardVM.bloodGroups, id: \.self) { g in
                            Button { Haptic.selection(); blood = (blood == g ? nil : g) } label: {
                                Text(verbatim: g).font(.figure(16, relativeTo: .body)).frame(maxWidth: .infinity, minHeight: 44)
                                    .foregroundStyle(blood == g ? NirColor.onAccent : NirColor.ink)
                                    .background(blood == g ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(blood == g ? NirColor.ink : NirColor.line, lineWidth: 1))
                            }.buttonStyle(.plain).accessibilityAddTraits(blood == g ? .isSelected : [])
                        }
                    }
                }
                if let e = vm.error { Notice(verbatim: e, severity: .info) }
                Button { Task { if await vm.saveContact(name: name.trimmingCharacters(in: .whitespaces), phone: phone.trimmingCharacters(in: .whitespaces), blood: blood) { dismiss() } } } label: { Text("common.save").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).disabled(!valid || vm.busy).accessibilityIdentifier("ec-save")
            }
        }
        .onAppear {
            guard !started else { return }; started = true
            name = vm.card?.emergencyContact?.name ?? ""; phone = vm.card?.emergencyContact?.phone ?? ""; blood = vm.card?.bloodGroup
            vm.error = nil
        }
    }
}
