import SwiftUI

/// Caregiver mode: invites for me, a code box, and the people I look after. Read only.
struct CaregiverHomeView: View {
    @Environment(CaregiverStore.self) private var store
    @State private var code = ""
    @State private var error: String?
    @State private var busy = false
    @State private var open: CaregiverPatient?

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("cg.looking_after", subtitle: "cg.looking.sub", icon: "person.crop.circle.badge.checkmark")
            if let error { Notice(verbatim: error, severity: .info) }
            if !store.invites.isEmpty {
                NirGroup(header: "cg.invites") {
                    ForEach(store.invites) { i in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: i.patientName ?? "\u{2013}").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                            Text(verbatim: i.scopes.map { L.t("cg.scope.\($0)") }.joined(separator: ", ")).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 8) {
                                Button { Task { error = await store.answer(i, accept: true) } } label: { Text("cg.accept").frame(minWidth: 80) }.buttonStyle(.kit(.primary, compact: true))
                                Button { Task { error = await store.answer(i, accept: false) } } label: { Text("cg.decline").frame(minWidth: 80) }.buttonStyle(.kit(.secondary, compact: true))
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                    }
                }
            }
            NirGroup(header: "cg.redeem") {
                VStack(alignment: .leading, spacing: 12) {
                    Field(label: "cg.code.label", text: $code, mono: true, id: "cg-redeem-code")
                    Button { Task { busy = true; error = await store.redeem(code); if error == nil { code = "" }; busy = false } } label: { Text("cg.redeem.go").frame(maxWidth: .infinity) }
                        .buttonStyle(.kit(.primary, fullWidth: true)).disabled(busy || code.trimmingCharacters(in: .whitespaces).count < 6).accessibilityIdentifier("cg-redeem")
                }.padding(.vertical, 12)
            }
            NirGroup(header: "cg.people") {
                if store.patients.isEmpty { EmptyState("cg.people.empty").padding(.vertical, 8) }
                ForEach(store.patients) { p in
                    Button { open = p } label: {
                        ListRow(icon: "person", title: Text(verbatim: p.patientName ?? "\u{2013}"), subtitle: Text(verbatim: p.scopes.map { L.t("cg.scope.\($0)") }.joined(separator: ", ")))
                    }.buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $open) { CaregiverPatientView(link: $0) }
        .task { await store.loadCaring() }
        .refreshable { await store.loadCaring() }
    }
}

private enum CGTab: String, Hashable { case doses, appointments, messages }

/// One patient, read only: only the parts the patient allowed.
struct CaregiverPatientView: View {
    let link: CaregiverPatient
    @State private var tab: CGTab = .doses
    @State private var day = Date()
    @State private var doses: [CGDose] = []
    @State private var appts: [CGAppointment] = []
    @State private var msgs: [CGMessage] = []
    @State private var loaded = false
    @State private var error: String?

    private var tabs: [CGTab] { [CGTab.doses, .appointments, .messages].filter { link.scopes.contains($0.rawValue) } }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader(verbatim: link.patientName ?? "\u{2013}", icon: "person.crop.circle", chips: link.expiresAt.map { [PageChip(text: L.t("cg.until", Day.long($0)), icon: "clock")] } ?? [])
            if tabs.count > 1 { ChipTabs(options: tabs.map { ($0, LocalizedStringKey("cg.scope.\($0.rawValue)")) }, selection: $tab) }
            if let error { Notice(verbatim: error, severity: .info) { Task { await load() } } }
            switch tab {
            case .doses: dosesSection
            case .appointments: apptSection
            case .messages: msgSection
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { if let f = tabs.first, !tabs.contains(tab) { tab = f }; await load() }
        .onChange(of: tab) { _, _ in Task { await load() } }
        .onChange(of: day) { _, _ in Task { await load() } }
        .refreshable { await load() }
    }

    private func load() async {
        error = nil
        let base = "/api/caregiver/patients/\(link.linkId)"
        do {
            switch tab {
            case .doses: doses = try await APIClient.shared.get("\(base)/doses?date=\(Day.iso(day))", as: [CGDose].self)
            case .appointments: appts = try await APIClient.shared.get("\(base)/appointments", as: [CGAppointment].self)
            case .messages: msgs = try await APIClient.shared.get("\(base)/messages", as: [CGMessage].self)
            }
        } catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    private func statusWord(_ s: String) -> String { let k = "cg.dose.\(s)"; let t = L.t(k); return t == k ? "\u{2013}" : t }

    @ViewBuilder private var dosesSection: some View {
        HStack {
            Button { day = Calendar.current.date(byAdding: .day, value: -1, to: day) ?? day } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel(Text("cg.prev_day"))
            Spacer()
            Text(verbatim: day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(L.locale))).font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink)
            Spacer()
            Button { day = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel(Text("cg.next_day"))
        }.buttonStyle(.plain).foregroundStyle(NirColor.ink)
        if loaded && doses.isEmpty && error == nil { NirGroup { EmptyState("cg.doses.empty").padding(.vertical, 8) } }
        else if !doses.isEmpty {
            NirGroup {
                ForEach(doses) { d in
                    ListRow(title: Text(verbatim: [d.name, d.doseText].compactMap { $0 }.joined(separator: " ")), subtitle: Text(verbatim: Fmt.time(d.scheduledAt)),
                            leading: { EmptyView() }, trailing: { StatusTag(verbatim: statusWord(d.status), d.status == "taken" ? .solid : (d.status == "pending" ? .dashed : .outline)) })
                }
            }
        }
    }

    @ViewBuilder private var apptSection: some View {
        if loaded && appts.isEmpty && error == nil { NirGroup { EmptyState("cg.appts.empty").padding(.vertical, 8) } }
        else if !appts.isEmpty {
            NirGroup {
                ForEach(appts) { a in
                    ListRow(title: Text(verbatim: Fmt.weekdayDayMonth(a.startsAt) + ", " + Fmt.time(a.startsAt)), subtitle: Text(verbatim: [a.doctorName, a.reason.flatMap { $0 == "-" ? nil : plainText($0) }].compactMap { $0 }.joined(separator: " \u{00B7} ")),
                            leading: { EmptyView() }, trailing: { EmptyView() })
                }
            }
        }
    }

    @ViewBuilder private var msgSection: some View {
        if loaded && msgs.isEmpty && error == nil { NirGroup { EmptyState("cg.msgs.empty").padding(.vertical, 8) } }
        else if !msgs.isEmpty {
            NirGroup {
                ForEach(msgs) { m in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: plainText(m.title) ?? "").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: [m.from, m.sentAt.map { Day.dateTime($0) }].compactMap { $0 }.joined(separator: " \u{00B7} ")).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        Text(verbatim: plainText(m.body) ?? "").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                }
            }
        }
    }
}
