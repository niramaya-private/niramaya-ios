import SwiftUI
import UniformTypeIdentifiers
import PhotosUI

@Observable @MainActor
final class RecordsVM {
    var plan: [CareItem] = []; var labs: [Lab] = []; var docs: [Doc] = []; var visits: [VisitSummary] = []
    var error: String?
    var loaded = false
    var uploading = false

    func load() async {
        error = nil
        do {
            async let l: [Lab] = APIClient.shared.get("/api/patients/me/labs")
            async let d: [Doc] = APIClient.shared.get("/api/patients/me/documents")
            async let v: [VisitSummary] = APIClient.shared.get("/api/patients/me/visit-summaries")
            (labs, docs, visits) = try await (l, d, v)
            plan = (try? await APIClient.shared.get("/api/patients/me/care-plan", as: CarePlan.self))?.items ?? []
        } catch { self.error = Self.text(error) }
        loaded = true
    }

    static func text(_ e: Error) -> String { (e as? APIError).map { L.error($0.code, fallback: $0.message) } ?? e.localizedDescription }

    func upload(data: Data, filename: String, mime: String) async {
        uploading = true; defer { uploading = false }
        do {
            let _: Doc = try await APIClient.shared.multipart("/api/patients/me/documents", file: ("file", filename, mime, data))
            Haptic.success()
            await load()
        } catch { self.error = Self.text(error) }
    }

    func upload(_ url: URL) async {
        let got = url.startAccessingSecurityScopedResource(); defer { if got { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        await upload(data: data, filename: url.lastPathComponent, mime: UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream")
    }

    func markDone(_ i: CareItem) async {
        do { try await APIClient.shared.fire("PATCH", "/api/care-items/\(i.id)", body: ["status": "done"]); Haptic.success(); await load() } catch { self.error = Self.text(error) }
    }
}

enum CareRoute: Hashable { case tasks, referrals, vaccinations }

/// The Care tab's sections.
enum CareSegment: Hashable {
    case records, prescriptions, appointments, results
    static var launch: CareSegment {
        switch Launch.value("-seg") {
        case "results": .results
        case "prescriptions": .prescriptions
        case "appointments": .appointments
        case "documents", "records": .records
        default: (Launch.open == "rx" || Launch.open == "rxpdf") ? .prescriptions : (Launch.open == "appointments" ? .appointments : .records)
        }
    }
}

/// Care: everything about my treatment, in four sections behind one row of pills.
struct RecordsView: View {
    /// Pushed from Care ("Your records"): keep the navigation bar so there is a way back.
    var pushed = false
    @Environment(AppState.self) private var app
    @State private var vm = RecordsVM()
    @State private var rx = RxVM()
    @State private var showAddDoc = false
    @State private var openVisit: VisitSummary?
    @State private var openDoc: Doc?
    @State private var showDone = false
    @State private var careRoute: CareRoute? = { switch Launch.open { case "tasks": .tasks; case "referrals": .referrals; case "vaccinations": .vaccinations; default: nil } }()
    @Environment(TasksStore.self) private var tasks
    @Environment(ReferralsStore.self) private var referrals

    var body: some View {
        @Bindable var app = app
        return ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader(pushed ? "care2.records" : "care.page_title", subtitle: "records.sub", icon: "folder")
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                ChipTabs(options: [(CareSegment.records, "care.seg.records"), (.prescriptions, "care.seg.prescriptions"), (.appointments, "care.seg.appointments"), (.results, "care.seg.results")], selection: $app.care)
                if app.offline { Notice("records.offline", severity: .info) }
                if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load(); await rx.load() } } }
            }
            switch app.care {
            case .records: recordsSection
            case .results: results
            case .prescriptions: PrescriptionsSection(vm: rx)
            case .appointments: AppointmentsView(embedded: true)
            }
        }
        .animation(.easeOut(duration: 0.12), value: app.care)
        .toolbar(pushed ? .visible : .hidden, for: .navigationBar)
        .navigationDestination(item: $openVisit) { VisitSummaryView(visit: $0) }
        .navigationDestination(item: $careRoute) { r in
            switch r { case .tasks: TasksView(); case .referrals: ReferralsView(); case .vaccinations: VaccinationsView() }
        }
        .sheet(isPresented: $showAddDoc) { AddDocumentSheet(vm: vm) }
        .sheet(item: $openDoc) { DocumentPreview(doc: $0, labs: vm.labs) }
        .task {
            await vm.load(); await rx.load()
            if !app.offline { await tasks.load(); await referrals.load() }
            if Launch.open == "visit" { openVisit = vm.visits.first }
        }
        .refreshable { await vm.load(); await rx.load() }
        .onRealtime { e in switch e { case .prescriptionUpdate, .resultUpdate, .notification, .resync: await vm.load(); await rx.load(); default: break } }
    }

    // MARK: visits

    private var waitingDocs: Int { vm.docs.filter { $0.status == "processing" || $0.status == "uploaded" }.count }

    @ViewBuilder private var recordsSection: some View {
        if vm.loaded {
            SummaryHero(headline: L.t("records.hero.reports", vm.docs.count), caption: waitingDocs > 0 ? L.t("records.hero.waiting", waitingDocs) : L.t("records.hero.visits", vm.visits.count), icon: "folder")
        }
        PageSection(index: 2) {
            Button { careRoute = .tasks } label: {
                RichRow(icon: "checklist", title: Text("task.title"), subtitle: tasks.items.contains(where: \.isOpen) ? Text(verbatim: L.plural("task.open_count", tasks.items.filter(\.isOpen).count)) : nil)
            }.buttonStyle(.kitPress).accessibilityIdentifier("open-tasks")
            Button { careRoute = .referrals } label: {
                RichRow(icon: "arrow.triangle.branch", title: Text("ref.title"), subtitle: referrals.waiting > 0 ? Text(verbatim: L.plural("ref.waiting_count", referrals.waiting)) : nil)
            }.buttonStyle(.kitPress).accessibilityIdentifier("open-referrals")
            Button { careRoute = .vaccinations } label: { RichRow(icon: "syringe", title: Text("vax.title")) }.buttonStyle(.kitPress).accessibilityIdentifier("open-vaccinations")
        }
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            SectionHeader("care.title", caption: vm.plan.isEmpty ? nil : L.t("care.open_count", openPlan.count))
            if vm.plan.isEmpty && vm.loaded { FriendlyEmpty(symbol: "list.bullet.clipboard", title: "care.none", reason: "care.none.reason") }
            else if !vm.plan.isEmpty {
                // Open items first with one hollow circle each; the finished ones sit behind one line, so a long plan never shows a column of identical ticks.
                if !openPlan.isEmpty { PageSection(index: 3) { ForEach(openPlan) { i in carePlanRow(i) } } }
                if !donePlan.isEmpty {
                    PageSection(index: 4) {
                        Button { Haptic.selection(); withAnimation(.smooth(duration: 0.2)) { showDone.toggle() } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(NirColor.accent).frame(width: 40, height: 40).accessibilityHidden(true)
                                Text(verbatim: L.t("care.done_count", donePlan.count)).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.down").rotationEffect(.degrees(showDone ? 180 : 0)).font(.system(size: 12, weight: .semibold)).foregroundStyle(NirColor.dim).accessibilityHidden(true)
                            }.frame(minHeight: 56).contentShape(Rectangle())
                        }.buttonStyle(.kitPress).accessibilityAddTraits(.isButton).accessibilityValue(Text(showDone ? "common.expanded" : "common.collapsed"))
                        if showDone { ForEach(donePlan) { i in carePlanRow(i) } }
                    }
                }
            }
        }
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            SectionHeader("records.visits")
            if vm.visits.isEmpty && vm.loaded { FriendlyEmpty(symbol: "stethoscope", title: "records.visits.empty", reason: "records.visits.reason") }
            else {
                PageSection(index: 5) {
                    ForEach(vm.visits) { v in
                        Button { openVisit = v } label: {
                            RichRow(icon: "stethoscope", title: Text(verbatim: L.t("visit.on", Fmt.dayMonth(v.createdAt))), chevron: true) {
                                if v.machineTranslated { StateChip(.draft, "visit.chip_draft") } else { StateChip(.confirmed, "visit.chip_confirmed") }
                            }
                        }.buttonStyle(.kitPress)
                    }
                }
            }
        }
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            SectionHeader("records.documents", caption: vm.docs.isEmpty ? nil : "\(vm.docs.count)")
            documents
        }
        Button { app.showShare = true } label: { Label("records.share", systemImage: "qrcode").frame(maxWidth: .infinity) }
            .buttonStyle(.kit(.secondary, fullWidth: true))
            .accessibilityIdentifier("share-records")
    }

    private var openPlan: [CareItem] { vm.plan.filter { $0.status == "pending" } }
    private var donePlan: [CareItem] { vm.plan.filter { $0.status == "done" || $0.status == "received" } }

    private func carePlanRow(_ i: CareItem) -> some View {
        let done = i.status == "done"
        let text = i.kind == "follow_up" ? L.t("care.kind.follow_up") : i.text
        var sub = i.kind == "follow_up" ? "" : L.t("care.kind." + i.kind)
        if let due = i.dueOn, i.status == "pending" { sub += (sub.isEmpty ? "" : " \u{00B7} ") + L.t("care.due", due.formatted(date: .abbreviated, time: .omitted)) }
        else if i.status == "received" { sub += " \u{00B7} " + L.t("care.status.received") }
        return HStack(spacing: 12) {
            IconDisc(symbol: i.kind == "test" ? "testtube.2" : (i.kind == "follow_up" ? "calendar.badge.clock" : "list.bullet"))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: text).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(done ? NirColor.dim2 : NirColor.ink).fixedSize(horizontal: false, vertical: true)
                if !sub.isEmpty { Text(verbatim: sub).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
            if i.kind != "test" && i.status == "pending" {
                Button { Haptic.success(); Task { await vm.markDone(i) } } label: { Image(systemName: "circle").font(.system(size: 22, weight: .regular)).foregroundStyle(NirColor.line).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel(Text("care.mark_done")).accessibilityHint(Text(verbatim: text))
            } else if done { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(NirColor.accent).accessibilityLabel(Text("care.status.done")) }
        }
        .padding(.vertical, 10).frame(minHeight: 56)
    }

    // MARK: results

    @ViewBuilder private var results: some View {
        if vm.labs.isEmpty && vm.loaded {
            EmptyCard(title: "records.results.empty") { Button("records.add_doc") { showAddDoc = true }.buttonStyle(.kitPrimary) }
        }
        VStack(alignment: .leading, spacing: KitLayout.stackGap) {
            ForEach(vm.labs) { l in
                KitPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: l.analyte).font(.ui(16, .uiStrong)).foregroundStyle(NirColor.ink)
                            Spacer()
                            labChip(l)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(verbatim: l.value.formatted(.number.precision(.fractionLength(0...2)))).font(.figure(34, relativeTo: .largeTitle)).tracking(-0.7).foregroundStyle(NirColor.ink)
                            Text(verbatim: l.unit ?? "").font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                        }
                        if let lo = l.refLow, let hi = l.refHigh { Text(L.t("results.range", lo.formatted(), hi.formatted(), l.unit ?? "")).font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                        else { Text("results.no_range").font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                        Text(LocalizedStringKey("results.sentence." + l.flag)).font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        if l.status != "confirmed" {
                            HStack(spacing: 8) { StateChip(.draft); Text("results.draft_note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                        }
                    }
                }
            }
        }
        if !vm.labs.isEmpty { KitFootnote(L.t("results.dash_note")) }
    }

    @ViewBuilder private func labChip(_ l: Lab) -> some View {
        switch l.flag {
        case "high", "low", "critical": SeverityChip(severity: .check, text: LocalizedStringKey("results.chip." + l.flag))
        case "normal": SeverityChip(severity: .fine, text: "results.chip.normal")
        default: StateChip(.unknown, "flag.unknown")
        }
    }

    // MARK: documents

    @ViewBuilder private var documents: some View {
        if vm.docs.isEmpty && vm.loaded && !vm.uploading {
            FriendlyEmpty(symbol: "doc.viewfinder", title: "records.docs.empty", reason: "records.docs.reason", actionTitle: "records.add_doc") { showAddDoc = true }
        } else {
            PageSection(index: 6) {
                if vm.uploading { RichRow(icon: "arrow.up.circle", title: Text("docs.uploading"), chevron: false) { ProgressView() } }
                ForEach(vm.docs) { d in
                    Button { openDoc = d } label: {
                        RichRow(icon: d.filename.lowercased().hasSuffix("pdf") ? "doc.richtext" : "photo", title: Text(verbatim: d.filename), chevron: true, trailingBelow: true) { docChip(d) }
                    }.buttonStyle(.kitPress)
                }
            }
            Button { showAddDoc = true } label: { Label("records.add_doc", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityIdentifier("add-document")
        }
    }

    @ViewBuilder private func docChip(_ d: Doc) -> some View {
        switch d.status {
        case "processed": StateChip(.draft, "docs.read_draft")
        case "processing", "uploaded": SeverityChip(severity: .info, text: LocalizedStringKey("doc." + d.status))
        case "failed": SeverityChip(severity: .notChecked, text: "doc.failed")
        default: StateChip(.unknown)
        }
    }
}

extension Doc: Hashable { static func == (a: Doc, b: Doc) -> Bool { a.id == b.id }; func hash(into h: inout Hasher) { h.combine(id) } }

struct DocumentPreview: View {
    let doc: Doc
    let labs: [Lab]
    var body: some View {
        NirSheet(title: "docs.preview") {
            Text(verbatim: doc.filename).font(.ui(16, .uiStrong)).foregroundStyle(NirColor.ink)
            if doc.status == "processed" {
                Notice("docs.preview.draft", severity: .info)
                StateChip(.draft, "docs.read_draft")
                KitPanel {
                    VStack(spacing: 0) {
                        ForEach(labs.filter { $0.status != "confirmed" }) { l in
                            HStack { Text(verbatim: l.analyte).font(.ui(15)); Spacer(); Text(verbatim: "\(l.value.formatted()) \(l.unit ?? "")").font(.figure(16)) }
                                .foregroundStyle(NirColor.ink).padding(.vertical, 8)
                        }
                    }
                }
            } else if doc.status == "failed" { Notice("docs.failed", severity: .info) }
            else { Notice("docs.reading") }
            if let n = doc.note { Text(verbatim: n).font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
        }
        .presentationDetents([.medium, .large])
    }
}
