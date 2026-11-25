import SwiftUI
import PDFKit

@Observable @MainActor
final class RxVM {
    var items: [Rx] = []
    var error: String?
    func load() async {
        do { items = try await APIClient.shared.get("/api/patients/me/prescriptions", as: [Rx].self) } catch { self.error = error.localizedDescription }
    }
}

struct PrescriptionsView: View {
    @State private var vm = RxVM()
    @State private var autoOpen: Rx?
    var body: some View {
        ScreenScroll {
            if let e = vm.error { ErrorBanner(message: e) { Task { await vm.load() } } }
            if vm.items.isEmpty && vm.error == nil { Card { Text("rx.none").foregroundStyle(Color.muted) } }
            ForEach(vm.items) { rx in
                NavigationLink { PrescriptionDetail(rx: rx) } label: {
                    Card {
                        HStack { Text(rx.number ?? "-").font(.headline); Spacer(); Badge(text: L.t("rxstatus.\(rx.status)"), tone: rx.status == "signed" ? .ok : .danger) }
                        Text(rx.items.filter { $0.action == "start" }.map(\.name).joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.muted)
                        if let d = rx.signedAt { Text(d.formatted(.dateTime.day().month().year().locale(L.locale))).font(.caption).foregroundStyle(Color.muted) }
                    }
                }.buttonStyle(.plain)
            }
        }
        .navigationTitle("records.prescriptions")
        .navigationDestination(item: $autoOpen) { PrescriptionDetail(rx: $0) }
        .task {
            await vm.load()
            if Launch.value("-open") == "rxpdf" { autoOpen = vm.items.first { $0.status == "signed" } }
        }
        .refreshable { await vm.load() }
    }
}

struct PrescriptionDetail: View {
    let rx: Rx
    @State private var pdf: Data?
    @State private var shareURL: URL?
    @State private var error: String?
    @State private var showPDF = false
    @State private var busy = false

    var body: some View {
        ScreenScroll {
            if let error { ErrorBanner(message: error) }
            Card(title: "rx.medicines") {
                ForEach(rx.items.filter { $0.action == "start" }) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(i.name) \(i.doseText ?? "")").font(.body.weight(.semibold))
                        Text(L.t("rx.schedule", i.times.count, i.times.joined(separator: ", "))).font(.caption).foregroundStyle(Color.muted)
                    }
                    Divider()
                }
                let stops = rx.items.filter { $0.action == "stop" }
                if !stops.isEmpty { Text(L.t("rx.stop", stops.map(\.name).joined(separator: ", "))).font(.subheadline).foregroundStyle(Color.danger) }
                if let f = rx.followUpDays { Text(L.t("rx.follow_up", f)).font(.subheadline) }
            }
            if rx.status == "signed" {
                Button("rx.open_pdf") { Task { await openPDF() } }.buttonStyle(PrimaryButton()).disabled(busy).accessibilityIdentifier("open-pdf")
                Button("rx.share") { Task { await share() } }.buttonStyle(.bordered).disabled(busy)
                if let shareURL { ShareLink(item: shareURL) { Label(shareURL.absoluteString, systemImage: "square.and.arrow.up").font(.caption) } }
            } else { Badge(text: L.t("rxstatus.voided"), tone: .danger) }
        }
        .navigationTitle(rx.number ?? "")
        .task { if Launch.value("-open") == "rxpdf", rx.status == "signed" { await openPDF() } }
        .sheet(isPresented: $showPDF) { if let pdf { PDFSheet(data: pdf) } }
    }

    private func openPDF() async {
        busy = true; defer { busy = false }
        do { pdf = try await APIClient.shared.bytes("/api/prescriptions/\(rx.id)/pdf"); showPDF = true } catch { self.error = error.localizedDescription }
    }

    private func share() async {
        busy = true; defer { busy = false }
        do {
            let s: SharePath = try await APIClient.shared.post("/api/prescriptions/\(rx.id)/share", ["days": 7])
            shareURL = URL(string: s.path, relativeTo: Config.baseURL)?.absoluteURL
        } catch { self.error = error.localizedDescription }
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
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView(); v.autoScales = true; v.document = PDFDocument(data: data); return v
    }
    func updateUIView(_ v: PDFView, context: Context) {}
}
