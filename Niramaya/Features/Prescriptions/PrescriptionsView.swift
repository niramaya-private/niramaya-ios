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
        VStack(alignment: .leading, spacing: HomeLayout.sectionGap) {
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
            if vm.items.isEmpty && vm.loaded && vm.error == nil { NirGroup { EmptyState("rx.empty").padding(.vertical, 8) } }
            if let first = vm.items.first { PrescriptionBody(rx: first, expanded: true) }
            if vm.items.count > 1 {
                NirGroup(header: "rx.earlier") {
                    ForEach(vm.items.dropFirst()) { rx in
                        NavigationLink { PrescriptionDetail(rx: rx) } label: {
                            HStack(spacing: 12) {
                                IconTile(symbol: "doc.text", size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    RxNumber(number: rx.number, size: 16)
                                    if let d = rx.signedAt { Text(verbatim: Fmt.dayMonth(d)).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                                }
                                Spacer(minLength: 4); Chevron()
                            }.padding(.vertical, 10).frame(minHeight: 60).contentShape(Rectangle())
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
        VStack(alignment: .leading, spacing: 12) {
            NirGroup {
                AdaptiveStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        RxNumber(number: rx.number, size: 17)
                        if let d = rx.signedAt { Text(verbatim: d.formatted(.dateTime.day().month(.wide).year().locale(L.locale))).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                    }
                    Spacer(minLength: 0)
                    if rx.status == "signed" { StateChip(.confirmed, "rxstatus.signed") } else if rx.status == "voided" { SeverityChip(severity: .stop) } else { StateChip(.draft, "rxstatus.draft") }
                }
                .padding(.vertical, 12)
                ForEach(rx.items.filter { $0.action == "start" }) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "\(i.name) \(i.doseText ?? "")").font(.figure(16, relativeTo: .body)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: L.plural("rx.times_a_day", i.times.count) + (i.times.isEmpty ? "" : ", " + i.times.joined(separator: ", "))).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                }
                let stops = rx.items.filter { $0.action == "stop" }
                if !stops.isEmpty { Text(L.t("rx.stop", stops.map(\.name).joined(separator: ", "))).font(.ui(15, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12) }
                if let f = rx.followUpDays { Text(L.t("rx.follow_up", f)).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12) }
            }

            if let error { Notice(verbatim: error, severity: .info) }
            if rx.status == "signed" {
                AdaptiveStack(spacing: 12) {
                    Button { Task { await openPDF() } } label: { Text("rx.open_pdf") }.buttonStyle(.kit(.primary, fullWidth: true)).disabled(busy).accessibilityIdentifier("open-pdf")
                    Button { Task { await share() } } label: { Text("rx.share") }.buttonStyle(.kit(.secondary, fullWidth: true)).disabled(busy)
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

/// A prescription number on one line, shrinking before it would ever break in the middle of the number.
struct RxNumber: View {
    let number: String?
    var size: CGFloat = 16
    var body: some View {
        Text(verbatim: number ?? "-").font(.figure(size, relativeTo: .headline)).foregroundStyle(NirColor.ink)
            .lineLimit(1).minimumScaleFactor(0.45).allowsTightening(true)
    }
}
