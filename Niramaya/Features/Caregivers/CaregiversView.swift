import SwiftUI

/// The people who can see my doses, appointments and messages: invite, status, scopes, revoke, and what they looked at.
struct CaregiversView: View {
    @Environment(CaregiverStore.self) private var store
    @State private var inviting = false
    @State private var confirm: CaregiverLink?
    @State private var showLog = false
    @State private var caring = false
    @State private var showPast = false
    private var current: [CaregiverLink] { store.links.filter { $0.status == "active" || $0.status == "invited" } }
    private var past: [CaregiverLink] { store.links.filter { $0.status != "active" && $0.status != "invited" } }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("cg.title", subtitle: "cg.sub", icon: "person.2")
            if let e = store.error { Notice(verbatim: e, severity: .info) { Task { await store.loadMine() } } }
            if !store.loaded { SkeletonList(rows: 2) }
            else if current.isEmpty && store.error == nil {
                FriendlyEmpty(symbol: "person.2", title: "cg.empty", reason: "cg.empty.reason", actionTitle: "cg.invite") { inviting = true }
            } else if !current.isEmpty {
                SummaryHero(headline: L.t("cg.hero.count", current.filter { $0.status == "active" }.count), caption: current.contains { $0.status == "invited" } ? L.t("cg.hero.invited", current.filter { $0.status == "invited" }.count) : L.t("cg.hero.sub"), icon: "person.2")
                PageSection(index: 2) { ForEach(current) { l in row(l).nirSwipe(trailing: l.canRevoke ? SwipeAct(icon: "xmark.circle", label: "cg.revoke", tint: NirColor.alert) { confirm = l } : nil) } }
                Button { inviting = true } label: { Label("cg.invite", systemImage: "person.badge.plus").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("cg-invite")
            }
            if !past.isEmpty {
                Button { Haptic.selection(); withAnimation(.smooth(duration: 0.25)) { showPast.toggle() } } label: {
                    HStack { Text(verbatim: L.t("cg.past", past.count)).font(.ui(15, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2); Spacer(); Image(systemName: "chevron.down").rotationEffect(.degrees(showPast ? 180 : 0)).foregroundStyle(NirColor.dim) }
                        .frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(Text(showPast ? "common.expanded" : "common.collapsed"))
                if showPast { PageSection(index: 0) { ForEach(past) { l in row(l) } }.transition(.opacity) }
            }
            PageSection(index: 4) {
                Button { showLog = true } label: { RichRow(icon: "list.bullet.rectangle", title: Text("cg.log")) }.buttonStyle(.kitPress)
                Button { caring = true } label: { RichRow(icon: "person.crop.circle.badge.checkmark", title: Text("cg.looking_after"), subtitle: store.patients.isEmpty && store.invites.isEmpty ? nil : Text(verbatim: L.plural("cg.people_count", store.patients.count))) }.buttonStyle(.kitPress)
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showLog) { CaregiverLogView() }
        .navigationDestination(isPresented: $caring) { CaregiverHomeView() }
        .task { await store.loadMine(); await store.loadCaring() }
        .refreshable { await store.loadMine(); await store.loadCaring() }
        .sheet(isPresented: $inviting) { InviteCaregiverSheet() }
        .confirmationDialog(Text("cg.revoke.confirm"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button("cg.revoke", role: .destructive) { if let l = confirm { Task { await store.revoke(l) } } }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func row(_ l: CaregiverLink) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RichRow(icon: "person.crop.circle", title: Text(verbatim: l.title),
                    subtitle: Text(verbatim: [l.caregiverName != nil ? l.identifierMasked : nil, l.scopes.map { L.t("cg.scope.\($0)") }.joined(separator: ", ")].compactMap { $0 }.joined(separator: " \u{00B7} ")), chevron: false, trailingBelow: true) {
                StatusTag(key: l.tag.key, l.tag.style)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let e = l.expiresAt, l.status == "invited" || l.status == "active" { Text(verbatim: L.t("cg.until", Day.long(e))).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                if l.status == "active" { Text(verbatim: l.lastAccessAt.map { L.t("cg.last_seen", Fmt.ago($0)) } ?? L.t("cg.never_seen")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
            }.padding(.leading, 52)
            if l.canRevoke {
                Button(role: .destructive) { confirm = l } label: { Text("cg.revoke").frame(minHeight: 44, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.kitPress).foregroundStyle(NirColor.alert).padding(.leading, 52)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 4)
        .accessibilityElement(children: .contain)
    }
}

struct InviteCaregiverSheet: View {
    @Environment(CaregiverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var identifier = ""
    @State private var label = ""
    @State private var scopes: Set<String> = ["doses", "appointments"]
    @State private var days = 30
    @State private var error: String?
    @State private var busy = false
    @State private var made: CaregiverInviteMade?
    @State private var copied = false
    private static let all = ["doses", "appointments", "messages"]

    var body: some View {
        NirSheet(title: made == nil ? "cg.invite" : "cg.code.title") {
            if let made { codeView(made) } else { form }
        }
        .interactiveDismissDisabled(made != nil)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: KitLayout.stackGap) {
            Field(label: "cg.label", text: $label, id: "cg-label")
            Field(label: "cg.identifier", text: $identifier, keyboard: .emailAddress, id: "cg-identifier")
            NirGroup(header: "cg.scopes") {
                ForEach(Self.all, id: \.self) { s in
                    Button { Haptic.selection(); if scopes.contains(s) { scopes.remove(s) } else { scopes.insert(s) } } label: {
                        Row(title: Text(verbatim: L.t("cg.scope.\(s)"))) { Image(systemName: scopes.contains(s) ? "checkmark.square.fill" : "square").foregroundStyle(scopes.contains(s) ? NirColor.accent : NirColor.line).font(.system(size: 20)) }
                    }.buttonStyle(.plain).accessibilityAddTraits(scopes.contains(s) ? .isSelected : [])
                }
            }
            NirGroup {
                Stepper(value: $days, in: 1...90) { Text(verbatim: L.plural("cg.days", days)).font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink) }.frame(minHeight: 52)
            }
            if let error { Notice(verbatim: error, severity: .info) }
            Button { Task { await send() } } label: { Text("cg.create").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).disabled(busy || scopes.isEmpty).accessibilityIdentifier("cg-create")
        }
    }

    private func codeView(_ m: CaregiverInviteMade) -> some View {
        VStack(alignment: .leading, spacing: KitLayout.stackGap) {
            NirCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("cg.code.label").font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    Text(verbatim: m.inviteCode).font(.nir(.mono, size: 34, relativeTo: .title)).foregroundStyle(NirColor.ink).textSelection(.enabled).accessibilityIdentifier("cg-code")
                    Text("cg.code.once").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                }
            }
            Button { UIPasteboard.general.string = m.inviteCode; copied = true; Haptic.success() } label: { Label(copied ? "cg.code.copied" : "cg.code.copy", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }.buttonStyle(.kit(.secondary, fullWidth: true))
            ShareLink(item: m.inviteCode) { Label("cg.code.share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44) }.buttonStyle(.kit(.secondary, fullWidth: true))
            Button { dismiss() } label: { Text("common.done").frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true))
        }
    }

    private func send() async {
        busy = true; defer { busy = false }
        do { made = try await store.invite(identifier: identifier, label: label, scopes: Self.all.filter { scopes.contains($0) }, days: days) }
        catch { self.error = error.careText }
    }
}

struct CaregiverLogView: View {
    @Environment(CaregiverStore.self) private var store
    /// The API sends the event as a short phrase. A known phrase is translated, anything else is shown as it came.
    static func eventText(_ what: String) -> String { let k = "cg.event." + what; let s = L.t(k); return s == k ? what : s }
    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("cg.log", subtitle: "cg.log.sub", icon: "list.bullet.rectangle")
            if store.log.isEmpty { NirGroup { EmptyState("cg.log.empty").padding(.vertical, 8) } }
            else {
                NirGroup {
                    ForEach(store.log) { e in
                        ListRow(title: Text(verbatim: e.caregiverName ?? "\u{2013}"), subtitle: Text(verbatim: [e.what.map(Self.eventText), Day.dateTime(e.when)].compactMap { $0 }.joined(separator: " \u{00B7} ")),
                                leading: { Image(systemName: e.allowed == false ? "hand.raised" : "eye").font(.system(size: 17)).foregroundStyle(NirColor.dim2).frame(width: 28, height: 36).accessibilityHidden(true) },
                                trailing: { if e.allowed == false { StatusTag(key: "cg.denied", .outline) } })
                    }
                }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await store.loadMine() }
    }
}
