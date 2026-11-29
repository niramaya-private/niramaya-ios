import SwiftUI

struct EmergencyCardView: View {
    @Environment(AppState.self) private var app
    @State private var vm = EmergencyCardVM()
    @State private var editing = false
    @State private var confirmRevoke = false
    @State private var confirmClear = false

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("ec.title", subtitle: "ec.sub", icon: "staroflife")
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
        hurryCard(c)
        NirGroup(header: "ec.contact") {
            if let k = c.emergencyContact {
                FactRow(label: "ec.contact.name", value: k.name)
                if let tel = URL(string: "tel:" + k.phone.filter { $0.isNumber || $0 == "+" }) {
                    Link(destination: tel) { FactRow(label: "ec.contact.phone", value: k.phone, mono: true).frame(minHeight: 44) }.buttonStyle(.plain)
                } else { FactRow(label: "ec.contact.phone", value: k.phone, mono: true) }
            } else { FactRow(label: "state.unknown", value: nil) }
            Button { editing = true } label: { Text(c.emergencyContact == nil ? "ec.contact.add" : "ec.contact.edit").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(NirColor.accent).disabled(app.offline).accessibilityIdentifier("ec-edit")
            if c.emergencyContact != nil {
                Button(role: .destructive) { confirmClear = true } label: { Text("ec.contact.remove").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.alert).disabled(app.offline || vm.busy)
            }
        }
        linkSection(c)
    }

    /// The card to read in a hurry: big blood group, then what could matter in an emergency as plain chips, then one tap to call and one to share.
    private func hurryCard(_ c: EmergencyCardData) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: c.bloodGroup ?? "\u{2013}").font(.nir(.mono, size: 56, relativeTo: .largeTitle)).foregroundStyle(NirColor.stageInk).minimumScaleFactor(0.6).lineLimit(1)
                Text("ec.blood_group").font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.stageDim)
                Spacer(minLength: 0)
            }
            chipBlock("ec.allergies", known: c.knowsAllergies, items: c.shownAllergies.map { [$0.substance, $0.severity].compactMap { $0 }.joined(separator: ", ") }, icon: "exclamationmark.triangle.fill")
            chipBlock("ec.conditions", known: c.knowsConditions, items: c.shownConditions.map(\.name), icon: "heart.text.square")
            chipBlock("ec.medicines", known: c.knowsMedicines, items: c.shownMedicines.map { [$0.name, $0.doseText].compactMap { $0 }.joined(separator: " ") }, icon: "pills")
            AdaptiveStack(spacing: 10) {
                if let k = c.emergencyContact, let tel = URL(string: "tel:" + k.phone.filter { $0.isNumber || $0 == "+" }) {
                    Link(destination: tel) { Label(L.t("ec.call", k.name), systemImage: "phone.fill").frame(maxWidth: .infinity) }.buttonStyle(HeroButton(primary: true)).accessibilityIdentifier("ec-call")
                }
                ShareLink(item: summary(c)) { Label("ec.share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }.buttonStyle(HeroButton(primary: c.emergencyContact == nil))
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(NirColor.stage, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .nirEntrance(1)
    }

    private func chipBlock(_ title: LocalizedStringKey, known: Bool, items: [String], icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.6).textCase(.uppercase).foregroundStyle(NirColor.stageDim)
            if !known { Text("state.unknown").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.stageDim) }
            else if items.isEmpty { Text("common.none").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.stageDim) }
            else {
                WrapLayout(spacing: 8) {
                    ForEach(items, id: \.self) { t in
                        Label { Text(verbatim: t).font(.ui(15, .uiStrong, relativeTo: .subheadline)).lineLimit(3).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: icon).font(.system(size: 11)) }
                            .foregroundStyle(NirColor.stageInk).padding(.horizontal, 12).padding(.vertical, 7).background(NirColor.stageWash, in: Capsule())
                    }
                }
            }
        }
    }

    private func summary(_ c: EmergencyCardData) -> String {
        var lines = [L.t("ec.title")]
        if let b = c.bloodGroup { lines.append("\(L.t("ec.blood_group")): \(b)") }
        if !c.shownAllergies.isEmpty { lines.append("\(L.t("ec.allergies")): " + c.shownAllergies.map(\.substance).joined(separator: ", ")) }
        if !c.shownConditions.isEmpty { lines.append("\(L.t("ec.conditions")): " + c.shownConditions.map(\.name).joined(separator: ", ")) }
        if !c.shownMedicines.isEmpty { lines.append("\(L.t("ec.medicines")): " + c.shownMedicines.map { [$0.name, $0.doseText].compactMap { $0 }.joined(separator: " ") }.joined(separator: ", ")) }
        if let k = c.emergencyContact { lines.append("\(L.t("ec.contact")): \(k.name) \(k.phone)") }
        return lines.joined(separator: "\n")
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
                    Button { Task { await vm.turnOnLink() } } label: { Text("ec.link.renew").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                        .buttonStyle(.plain).foregroundStyle(NirColor.accent).disabled(app.offline || vm.busy)
                }
                FactRow(label: "ec.link.views", value: c.publicLink?.views30d.map { "\($0)" })
                Button(role: .destructive) { confirmRevoke = true } label: { Text("ec.link.revoke").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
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
