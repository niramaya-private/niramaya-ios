import SwiftUI
import PDFKit

@Observable @MainActor
final class RxVM {
    var items: [Rx] = []
    var error: String?
    var loaded = false
    func load() async {
        do { items = try await APIClient.shared.get("/api/patients/me/prescriptions", as: [Rx].self); error = nil }
        catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
        loaded = true
    }
}

/// Newest prescription expanded, earlier ones as rows. Used inside the Records Prescriptions segment.
struct PrescriptionsSection: View {
    var vm: RxVM
    @State private var openRx: Rx?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let e = vm.error { Notice(verbatim: e, severity: .check) { Task { await vm.load() } } }
            if vm.items.isEmpty && vm.loaded && vm.error == nil { Card { EmptyState(icon: "doc.richtext", title: "rx.empty") } }
            if let first = vm.items.first { PrescriptionBody(rx: first, expanded: true) }
            if vm.items.count > 1 {
                SectionLabel("rx.earlier")
                RowGroup {
                    ForEach(vm.items.dropFirst()) { rx in
                        NavigationLink { PrescriptionDetail(rx: rx) } label: {
                            Row(icon: "doc.text", title: Text(verbatim: rx.number ?? "-"), subtitle: Text(verbatim: rx.signedAt.map { Fmt.dayMonth($0) } ?? ""), mono: true) { Chevron() }
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct PrescriptionBody: View {
    let rx: Rx
    var expanded = false
    @State private var pdf: Data?
    @State private var shareURL: URL?
    @State private var error: String?
    @State private var showPDF = false
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Card {
                HStack {
                    Text(verbatim: rx.number ?? "-").font(.data(17, .medium)).foregroundStyle(Color.ink)
                    Spacer()
                    if rx.status == "signed" { StateChip(.confirmed, "rxstatus.signed") } else if rx.status == "voided" { SeverityChip(severity: .stop) } else { StateChip(.draft, "rxstatus.draft") }
                }
                if let d = rx.signedAt { Text(verbatim: d.formatted(.dateTime.day().month(.wide).year().locale(L.locale))).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
                ForEach(rx.items.filter { $0.action == "start" }) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(i.name) \(i.doseText ?? "")").font(.data(16, .medium, relativeTo: .body)).foregroundStyle(Color.ink)
                        Text(L.t("rx.schedule", i.times.count, i.times.joined(separator: ", "))).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted)
                    }
                    Divider().overlay(Color.line)
                }
                let stops = rx.items.filter { $0.action == "stop" }
                if !stops.isEmpty { Text(L.t("rx.stop", stops.map(\.name).joined(separator: ", "))).font(.ui(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.check) }
                if let f = rx.followUpDays { Text(L.t("rx.follow_up", f)).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.ink) }
            }
            if let error { Notice(verbatim: error, severity: .check) }
            if rx.status == "signed" {
                AdaptiveStack(spacing: Space.m) {
                    Button { Task { await openPDF() } } label: { Text("rx.open_pdf") }.buttonStyle(.primary).disabled(busy).accessibilityIdentifier("open-pdf")
                    Button { Task { await share() } } label: { Text("rx.share") }.buttonStyle(.secondary).disabled(busy)
                }
                if let shareURL { ShareLink(item: shareURL) { Label { Text(verbatim: shareURL.absoluteString).font(.ui(13, relativeTo: .footnote)) } icon: { Image(systemName: "square.and.arrow.up") } } }
            }
        }
        .sheet(isPresented: $showPDF) { if let pdf { PDFSheet(data: pdf) } }
        .task { if Launch.open == "rxpdf", rx.status == "signed", expanded { await openPDF() } }
    }

    private func openPDF() async {
        busy = true; defer { busy = false }
        do { pdf = try await APIClient.shared.bytes("/api/prescriptions/\(rx.id)/pdf"); showPDF = true } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    private func share() async {
        busy = true; defer { busy = false }
        do {
            let s: SharePath = try await APIClient.shared.post("/api/prescriptions/\(rx.id)/share", ["days": 7])
            shareURL = URL(string: s.path, relativeTo: Config.baseURL)?.absoluteURL
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }
}

struct PrescriptionDetail: View {
    let rx: Rx
    var body: some View {
        ScreenScroll { PrescriptionBody(rx: rx) }.navigationTitle(rx.number ?? "").navigationBarTitleDisplayMode(.inline)
    }
}

struct PDFSheet: View {
    let data: Data
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            PDFKitView(data: data).ignoresSafeArea(edges: .bottom)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("common.done") { dismiss() } } }
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.document = PDFDocument(data: data); return v }
    func updateUIView(_ v: PDFView, context: Context) {}
}
