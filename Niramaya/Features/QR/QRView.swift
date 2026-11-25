import SwiftUI
import CoreImage.CIFilterBuiltins

@Observable @MainActor
final class QRVM {
    var allowWrite = true
    var allowRecord = false
    var minutes = 120
    var code: QRCode?
    var image: UIImage?
    var grants: [Grant] = []
    var error: String?
    var busy = false

    func make() async {
        busy = true; error = nil; defer { busy = false }
        let scopes = ["read"] + (allowWrite ? ["write"] : []) + (allowRecord ? ["record"] : [])
        do {
            let c: QRCode = try await APIClient.shared.call("POST", "/api/patients/me/qr", body: QRBody(scopes: scopes, duration_minutes: minutes))
            code = c; image = Self.render(c.qrString)
            #if DEBUG
            try? c.qrString.write(to: URL.documentsDirectory.appending(path: "last_qr.txt"), atomically: true, encoding: .utf8)
            #endif
            await loadGrants()
        } catch { self.error = error.localizedDescription }
    }

    func cancel() async {
        do { try await APIClient.shared.fire("DELETE", "/api/patients/me/qr", body: Optional<Empty>.none); code = nil; image = nil; await loadGrants() } catch { self.error = error.localizedDescription }
    }

    func loadGrants() async { grants = (try? await APIClient.shared.get("/api/patients/me/access-grants", as: [Grant].self)) ?? [] }

    func revoke(_ g: Grant) async {
        do { try await APIClient.shared.fire("DELETE", "/api/patients/me/access-grants/\(g.id)", body: Optional<Empty>.none); await loadGrants() } catch { self.error = error.localizedDescription }
    }

    struct QRBody: Encodable { let scopes: [String]; let duration_minutes: Int }

    static func render(_ s: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator(); f.message = Data(s.utf8); f.correctionLevel = "L"  // fewer squares per side, easier for a small camera
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)), let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct QRView: View {
    @State private var vm = QRVM()
    var body: some View {
        ScreenScroll {
            if let e = vm.error { ErrorBanner(message: e) }
            Card(title: "qr.choose") {
                Toggle("qr.read", isOn: .constant(true)).disabled(true)
                Toggle("qr.write", isOn: $vm.allowWrite).accessibilityIdentifier("allow-write")
                Toggle("qr.record", isOn: $vm.allowRecord).accessibilityIdentifier("allow-record")
                if vm.allowRecord { Text("qr.record_help").font(.caption).foregroundStyle(Color.draft) }
                Picker("qr.duration", selection: $vm.minutes) { ForEach([30, 60, 120, 240], id: \.self) { Text(L.t("qr.minutes", $0)).tag($0) } }.pickerStyle(.segmented)
                Button("qr.show") { Task { await vm.make() } }.buttonStyle(PrimaryButton()).disabled(vm.busy).accessibilityIdentifier("show-qr")
            }
            if let img = vm.image, let c = vm.code {
                Card {
                    Image(uiImage: img).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 260).frame(maxWidth: .infinity).accessibilityIdentifier("qr-image")
                    Text(L.t("qr.scan_before", c.scanBefore.formatted(.dateTime.hour().minute().locale(L.locale)))).font(.subheadline)
                    Text(L.t("qr.access_for", c.accessMinutes, c.scopes.map { L.t("scope.\($0)") }.joined(separator: ", "))).font(.caption).foregroundStyle(Color.muted)
                    Button("qr.cancel", role: .destructive) { Task { await vm.cancel() } }
                }
            }
            Card(title: "qr.who") {
                if vm.grants.isEmpty { Text("qr.nobody").foregroundStyle(Color.muted) }
                ForEach(vm.grants) { g in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(g.granteeName ?? "Doctor").font(.body.weight(.semibold))
                            Text(L.t("qr.until", g.expiresAt.formatted(.dateTime.hour().minute().locale(L.locale)), g.scopes.map { L.t("scope.\($0)") }.joined(separator: ", "))).font(.caption).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        if g.active { Button("qr.revoke", role: .destructive) { Task { await vm.revoke(g) } }.font(.caption) }
                    }.buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle("qr.title")
        .task { await vm.loadGrants(); if Launch.value("-autoqr") != nil { vm.allowRecord = Launch.value("-autoqr") == "record"; await vm.make() } }
    }
}
