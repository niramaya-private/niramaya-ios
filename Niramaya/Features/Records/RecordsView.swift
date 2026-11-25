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

struct RecordsView: View {
    enum Segment: Hashable { case visits, results, documents, prescriptions }
    @Environment(AppState.self) private var app
    @State private var vm = RecordsVM()
    @State private var rx = RxVM()
    @State private var segment: Segment
    @State private var showAddDoc = false
    @State private var openVisit: VisitSummary?
    @State private var openDoc: Doc?

    init(initial: Segment? = nil) {
        let o = Launch.value("-seg")
        let fromLaunch: Segment? = o == "results" ? .results : o == "documents" ? .documents : o == "prescriptions" ? .prescriptions : nil
        _segment = State(initialValue: initial ?? fromLaunch ?? (Launch.open == "rx" || Launch.open == "rxpdf" ? .prescriptions : .visits))
    }

    var body: some View {
        ScreenScroll(spacing: Space.l) {
            PageHeader("records.title")
            Segments(options: [(.visits, "records.visits"), (.results, "records.results"), (.documents, "records.documents"), (.prescriptions, "records.prescriptions")], selection: $segment)
            if app.offline { Notice("records.offline", severity: .info) }
            if let e = vm.error { Notice(verbatim: e, severity: .check) { Task { await vm.load(); await rx.load() } } }
            Group {
                switch segment {
                case .visits: visits
                case .results: results
                case .documents: documents
                case .prescriptions: PrescriptionsSection(vm: rx)
                }
            }
            .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.12), value: segment)
        .simultaneousGesture(DragGesture(minimumDistance: 50).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
            let all: [Segment] = [.visits, .results, .documents, .prescriptions]
            guard let i = all.firstIndex(of: segment) else { return }
            let j = v.translation.width < 0 ? min(i + 1, 3) : max(i - 1, 0)
            if j != i { Haptic.selection(); segment = all[j] }
        })
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { app.showShare = true } label: { Label("records.share", systemImage: "qrcode") }.buttonStyle(.primary)
                .padding(.horizontal, Space.margin).padding(.top, Space.s).padding(.bottom, 26).background(Color.paper)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityIdentifier("share-records")
        }
        .navigationBarHidden(true)
        .navigationDestination(item: $openVisit) { VisitSummaryView(visit: $0) }
        .sheet(isPresented: $showAddDoc) { AddDocumentSheet(vm: vm) }
        .sheet(item: $openDoc) { DocumentPreview(doc: $0, labs: vm.labs) }
        .task {
            await vm.load(); await rx.load()
            if Launch.open == "visit" { openVisit = vm.visits.first }
        }
        .refreshable { await vm.load(); await rx.load() }
    }

    // MARK: visits

    @ViewBuilder private var visits: some View {
        Card(title: "care.title") {
            if !vm.plan.isEmpty { StateChip(.confirmed, "care.chip_confirmed") }
            if vm.plan.isEmpty { Text("care.none").font(.bodyUI).foregroundStyle(Color.muted) }
            ForEach(vm.plan) { i in
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.s) {
                        Chip(text: Text(LocalizedStringKey("care.kind.\(i.kind)")), fg: .accentText)
                        Chip(text: Text(LocalizedStringKey("care.status.\(i.status)")), icon: i.status == "done" ? "checkmark" : nil, fg: i.status == "done" ? .fine : (i.status == "received" ? .check : .muted), dashed: i.status == "received")
                    }
                    if i.kind != "follow_up" { Text(verbatim: i.text).font(.rowTitle).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true) }
                    if let due = i.dueOn, i.status == "pending" { Text(L.t("care.due", due.formatted(date: .abbreviated, time: .omitted))).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
                    if i.kind != "test" && i.status == "pending" { Button { Task { await vm.markDone(i) } } label: { Text("care.mark_done") }.buttonStyle(.quiet) }
                }
            }
            Text("care.note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
        }
        if vm.visits.isEmpty && vm.loaded { Card { EmptyState(icon: "stethoscope", title: "records.visits.empty") } }
        else {
            RowGroup {
                ForEach(vm.visits) { v in
                    Button { openVisit = v } label: {
                        Row(icon: "stethoscope", title: Text(verbatim: L.t("visit.on", Fmt.dayMonth(v.createdAt)))) {
                            if v.machineTranslated { StateChip(.draft, "visit.chip_draft") } else { StateChip(.confirmed, "visit.chip_confirmed") }
                            Chevron()
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: results

    @ViewBuilder private var results: some View {
        if vm.labs.isEmpty && vm.loaded { Card { EmptyState(icon: "testtube.2", title: "records.results.empty", actionTitle: "records.add_doc", action: { showAddDoc = true }) } }
        ForEach(vm.labs) { l in
            Card {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: l.analyte).font(.rowTitle).foregroundStyle(Color.ink)
                    Spacer()
                    labChip(l)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: l.value.formatted(.number.precision(.fractionLength(0...2)))).font(.data(30, .medium, relativeTo: .title)).foregroundStyle(Color.ink)
                    Text(verbatim: l.unit ?? "").font(.data(15, relativeTo: .subheadline)).foregroundStyle(Color.muted)
                }
                if let lo = l.refLow, let hi = l.refHigh { Text(L.t("results.range", lo.formatted(), hi.formatted(), l.unit ?? "")).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
                else { Text("results.no_range").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
                Text(LocalizedStringKey("results.sentence.\(l.flag)")).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                if l.status != "confirmed" {
                    HStack(spacing: Space.s) { StateChip(.draft); Text("results.draft_note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
                }
            }
        }
        if !vm.labs.isEmpty { Text("results.dash_note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
    }

    @ViewBuilder private func labChip(_ l: Lab) -> some View {
        switch l.flag {
        case "high", "low", "critical": Chip(text: Text(LocalizedStringKey("results.chip.\(l.flag)")), icon: "exclamationmark.triangle.fill", fg: .check, bg: .checkBg)
        case "normal": Chip(text: Text("results.chip.normal"), icon: "checkmark.circle.fill", fg: .fine, bg: .fineBg)
        default: StateChip(.unknown, "flag.unknown")
        }
    }

    // MARK: documents

    @ViewBuilder private var documents: some View {
        Button { showAddDoc = true } label: { Label("records.add_doc", systemImage: "camera") }.buttonStyle(.secondary).accessibilityIdentifier("add-document")
        if vm.uploading { Notice("docs.uploading") }
        if vm.docs.isEmpty && vm.loaded { Card { EmptyState(icon: "doc.viewfinder", title: "records.docs.empty") } }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Space.m)], spacing: Space.m) {
            ForEach(vm.docs) { d in
                Button { openDoc = d } label: {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Image(systemName: d.filename.lowercased().hasSuffix("pdf") ? "doc.richtext" : "photo").font(.system(size: 26)).foregroundStyle(Color.accentText)
                            .frame(maxWidth: .infinity, minHeight: 64).background(Color.neem50, in: RoundedRectangle(cornerRadius: Radius.input))
                        Text(verbatim: d.filename).font(.ui(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                        docChip(d)
                    }
                    .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card)).overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.line))
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func docChip(_ d: Doc) -> some View {
        switch d.status {
        case "processed": StateChip(.draft, "docs.read_draft")
        case "processing", "uploaded": Chip(text: Text(LocalizedStringKey("doc.\(d.status)")), icon: "clock", fg: .info, bg: .infoBg)
        case "failed": Chip(text: Text("doc.failed"), icon: "exclamationmark.triangle.fill", fg: .check, bg: .checkBg)
        default: StateChip(.unknown)
        }
    }
}

extension Doc: Hashable { static func == (a: Doc, b: Doc) -> Bool { a.id == b.id }; func hash(into h: inout Hasher) { h.combine(id) } }

struct DocumentPreview: View {
    let doc: Doc
    let labs: [Lab]
    var body: some View {
        SheetScaffold(title: "docs.preview") {
            Text(verbatim: doc.filename).font(.rowTitle).foregroundStyle(Color.ink)
            if doc.status == "processed" {
                Notice("docs.preview.draft", severity: .check)
                StateChip(.draft, "docs.read_draft")
                ForEach(labs.filter { $0.status != "confirmed" }) { l in
                    HStack { Text(verbatim: l.analyte).font(.bodyUI); Spacer(); Text(verbatim: "\(l.value.formatted()) \(l.unit ?? "")").font(.data(16, .medium)) }.foregroundStyle(Color.ink)
                }
            } else if doc.status == "failed" { Notice("docs.failed", severity: .check) }
            else { Notice("docs.reading") }
            if let n = doc.note { Text(verbatim: n).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
        }
    }
}
