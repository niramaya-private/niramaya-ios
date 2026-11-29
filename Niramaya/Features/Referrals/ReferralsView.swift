import SwiftUI

struct ReferralsView: View {
    @Environment(ReferralsStore.self) private var store
    @State private var open: Referral?

    private var waiting: [Referral] { store.items.filter { $0.status == "sent" } }
    private var active: [Referral] { store.items.filter { $0.status == "patient_accepted" || $0.status == "doctor_accepted" } }
    private var closed: [Referral] { store.items.filter { !waiting.contains($0) && !active.contains($0) } }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("ref.title", subtitle: "ref.sub", icon: "arrow.triangle.branch")
            if let e = store.error { Notice(verbatim: e, severity: .info) { Task { await store.load() } } }
            if !store.loaded { SkeletonList(rows: 2) }
            else if store.items.isEmpty && store.error == nil { FriendlyEmpty(symbol: "arrow.triangle.branch", title: "ref.empty", reason: "ref.empty.reason") }
            else if !store.items.isEmpty {
                SummaryHero(headline: L.t("ref.hero.accepted", active.count), caption: waiting.isEmpty ? nil : L.t("ref.hero.waiting", waiting.count), icon: "arrow.triangle.branch")
                if !waiting.isEmpty { group("ref.group.waiting", waiting, index: 2) }
                if !active.isEmpty { group("ref.group.active", active, index: 3) }
                if !closed.isEmpty { group("ref.group.closed", closed, index: 4) }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $open) { ReferralDetailView(referral: $0) }
        .task { await store.load() }
        .refreshable { await store.load() }
        .onRealtime { e in switch e { case .notification, .resync: await store.load(); default: break } }
    }

    private func group(_ title: LocalizedStringKey, _ items: [Referral], index: Int) -> some View {
        PageSection(title: title, caption: "\(items.count)", index: index) {
            ForEach(items) { r in
                Button { Haptic.selection(); open = r } label: {
                    RichRow(icon: "arrow.triangle.branch", title: Text(verbatim: plainText(r.reason) ?? "\u{2013}"),
                            subtitle: Text(verbatim: [r.fromDoctor?.name.map { L.t("ref.from_n", $0) }, r.toLine.nilIfBlank.map { L.t("ref.to_n", $0) }].compactMap { $0 }.joined(separator: " \u{00B7} ")), chevron: true, trailingBelow: true) {
                        StatusTag(verbatim: r.tag.text, r.tag.style)
                    }
                }.buttonStyle(.kitPress)
            }
        }
    }
}

extension Referral {
    /// Sent, Accepted, Seen: where this referral is. A decline or an end stops the flow.
    var steps: [StepperStep] {
        let a = L.t("ref.step.sent"), b = L.t("ref.step.accepted"), c = L.t("ref.step.seen")
        switch status {
        case "sent": return [.init(label: a, state: .current), .init(label: b, state: .todo), .init(label: c, state: .todo)]
        case "patient_accepted": return [.init(label: a, state: .done), .init(label: b, state: .current), .init(label: c, state: .todo)]
        case "doctor_accepted": return [.init(label: a, state: .done), .init(label: b, state: .done), .init(label: c, state: .current)]
        case "completed": return [.init(label: a, state: .done), .init(label: b, state: .done), .init(label: c, state: .done)]
        case "declined": return [.init(label: a, state: .done), .init(label: b, state: .stopped), .init(label: c, state: .stopped)]
        default: return [.init(label: a, state: .done), .init(label: b, state: .done), .init(label: c, state: .stopped)]
        }
    }
}

struct ReferralDetailView: View {
    @State var referral: Referral
    @Environment(ReferralsStore.self) private var store
    @State private var days = 30
    @State private var error: String?
    @State private var pdf: Data?
    @State private var showPDF = false
    @State private var declining = false
    @State private var declineReason = ""
    @State private var confirmRevoke = false
    @State private var busy = false

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader(verbatim: plainText(referral.reason) ?? "\u{2013}", icon: "arrow.triangle.branch",
                       chips: [PageChip(text: referral.tag.text, tone: referral.status == "sent" ? .quiet : .accent)] + (referral.urgencyText.map { [PageChip(text: $0)] } ?? []))
            NirCard { StatusStepper(steps: referral.steps) }
            if let error { Notice(verbatim: error, severity: .info) }
            NirGroup {
                FactRow(label: "ref.from", value: referral.fromDoctor?.name)
                FactRow(label: "ref.to", value: referral.toLine.nilIfBlank)
                if referral.isExternal { FactRow(label: "ref.contact", value: referral.to?.contact) }
                if let n = plainText(referral.note), !n.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ref.note").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                        Text(verbatim: n).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                }
            }
            if let att = referral.attachments, !att.isEmpty {
                NirGroup(header: "ref.attached") {
                    ForEach(Array(att.enumerated()), id: \.offset) { _, a in
                        ListRow(title: Text(verbatim: a.label ?? a.type ?? "\u{2013}"), leading: { IconDisc(symbol: "paperclip") }, trailing: { EmptyView() })
                    }
                }
            }
            if referral.canRespond { respond }
            if referral.status == "patient_accepted" || referral.status == "doctor_accepted" || referral.status == "completed", let g = referral.grantExpiresAt, referral.status != "completed" {
                NirGroup { FactRow(label: "ref.access_until", value: Day.dateTime(g)) }
            }
            if referral.status == "sent", let o = referral.offerExpiresAt { NirGroup { FactRow(label: "ref.offer_until", value: Day.dateTime(o)) } }
            if referral.status == "declined", let r = plainText(referral.declineReason), !r.isEmpty { NirGroup { FactRow(label: "ref.decline_reason", value: r) } }
            if let reply = referral.reply, let t = plainText(reply.text), !t.isEmpty {
                NirGroup(header: "ref.reply") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: t).font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Text(verbatim: [reply.by, reply.at.map(Day.dateTime)].compactMap { $0 }.joined(separator: " \u{00B7} ")).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                }
            }
            VStack(spacing: KitLayout.stackGap) {
                Button { Task { await openLetter() } } label: { Label("ref.letter", systemImage: "doc.text").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.secondary, fullWidth: true)).disabled(busy).accessibilityIdentifier("ref-letter")
                if referral.canRevoke {
                    Button(role: .destructive) { confirmRevoke = true } label: { Text("ref.revoke").frame(maxWidth: .infinity) }.buttonStyle(.kit(.destructive, fullWidth: true)).disabled(busy).accessibilityIdentifier("ref-revoke")
                }
            }
            if let ev = referral.events, !ev.isEmpty {
                NirGroup(header: "ref.history") {
                    ForEach(Array(ev.enumerated()), id: \.offset) { _, e in
                        ListRow(title: Text(verbatim: L.t("ref.status.\(e.status ?? "")")), subtitle: Text(verbatim: [e.at.map(Day.dateTime), e.role.map { L.t("ref.role.\($0)") }].compactMap { $0 }.joined(separator: " \u{00B7} ")), leading: { EmptyView() }, trailing: { EmptyView() })
                    }
                }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task {
            if let d = await store.detail(referral.id) { referral = d }
            days = referral.consent?.defaultAccessDays ?? referral.accessDays ?? 30
            if !referral.durationChoices.contains(days) { days = referral.durationChoices.last ?? 30 }
        }
        .sheet(isPresented: $showPDF) { if let pdf { PDFSheet(data: pdf) } }
        .sheet(isPresented: $declining) { declineSheet }
        .confirmationDialog(Text("ref.revoke.confirm"), isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("ref.revoke", role: .destructive) { Task { await act { try await store.revoke(referral) } } }
            Button("common.cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private var respond: some View {
        if let c = referral.consent, let shared = c.whatIsShared, !shared.isEmpty {
            NirGroup(header: "ref.shared") {
                ForEach(Array(shared.enumerated()), id: \.offset) { _, s in ListRow(title: Text(verbatim: s), leading: { IconDisc(symbol: "checkmark") }, trailing: { EmptyView() }) }
            }
        }
        if referral.consent?.externalNoAccess != true && !referral.isExternal {
            VStack(alignment: .leading, spacing: 8) {
                Text("ref.duration").font(.ui(13.5, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                ChipTabs(options: referral.durationChoices.map { ($0, LocalizedStringKey(L.plural("ref.days", $0))) }, selection: $days)
            }
        }
        VStack(spacing: KitLayout.stackGap) {
            Button { Task { await act { try await store.accept(referral, days: days) } } } label: { Text("ref.accept").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).disabled(busy).accessibilityIdentifier("ref-accept")
            Button { declining = true } label: { Text("ref.decline").frame(maxWidth: .infinity) }.buttonStyle(.kit(.secondary, fullWidth: true)).disabled(busy).accessibilityIdentifier("ref-decline")
        }
    }

    private var declineSheet: some View {
        NirSheet(title: "ref.decline") {
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                MultilineField(label: "ref.decline_reason", text: $declineReason, limit: 300, minHeight: 72)
                Button { declining = false; Task { await act { try await store.decline(referral, reason: declineReason) } } } label: { Text("ref.decline").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.destructive, fullWidth: true)).disabled(busy)
            }
        }
    }

    /// Runs an action, then reads the referral again so the state and the history on screen are the API's.
    private func act(_ f: () async throws -> Void) async {
        busy = true; defer { busy = false }
        do { try await f(); error = nil; if let d = await store.detail(referral.id) { referral = d } }
        catch { self.error = error.careText; if let d = await store.detail(referral.id) { referral = d } }
    }

    private func openLetter() async {
        busy = true; defer { busy = false }
        do { pdf = try await store.letter(referral); showPDF = true; error = nil } catch { self.error = error.careText }
    }
}
