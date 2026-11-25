import SwiftUI
import CoreImage.CIFilterBuiltins

@Observable @MainActor
final class QRVM {
    var allowWrite = false
    var allowRecord = true
    var minutes = 60
    var code: QRCode?
    var createdAt = Date()
    var image: UIImage?
    var grants: [Grant] = []
    var ended = false
    var error: String?
    var busy = false

    func make() async {
        busy = true; error = nil; ended = false; defer { busy = false }
        let scopes = ["read"] + (allowWrite ? ["write"] : []) + (allowRecord ? ["record"] : [])
        do {
            let c: QRCode = try await APIClient.shared.call("POST", "/api/patients/me/qr", body: QRBody(scopes: scopes, duration_minutes: minutes))
            code = c; createdAt = Date(); image = Self.render(c.qrString)
            #if DEBUG
            try? c.qrString.write(to: URL.documentsDirectory.appending(path: "last_qr.txt"), atomically: true, encoding: .utf8)
            #endif
            await loadGrants()
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    func revoke() async {
        do {
            try? await APIClient.shared.fire("DELETE", "/api/patients/me/qr", body: Optional<Empty>.none)
            await loadGrants()
            for g in grants where g.active { try await APIClient.shared.fire("DELETE", "/api/patients/me/access-grants/\(g.id)", body: Optional<Empty>.none) }
            code = nil; image = nil; ended = true
            await loadGrants()
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    func loadGrants() async { grants = (try? await APIClient.shared.get("/api/patients/me/access-grants", as: [Grant].self)) ?? [] }
    var scanned: Grant? { grants.filter { $0.active }.max { $0.expiresAt < $1.expiresAt } }

    struct QRBody: Encodable { let scopes: [String]; let duration_minutes: Int }

    static func render(_ s: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator(); f.message = Data(s.utf8); f.correctionLevel = "L"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)), let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Bottom sheet: pick how long, show the code in a draining ring, revoke. Brightness goes to full while open.
struct ShareSheet: View {
    @State private var vm = QRVM()
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var previousBrightness: CGFloat = UIScreen.main.brightness
    @State private var confirmRevoke = false
    @State private var announced: Set<Int> = []

    var body: some View {
        SheetScaffold(title: "share.title") {
            Text("share.for_how_long").font(.sectionTitle).foregroundStyle(Color.muted)
            Segments(options: [(15, "share.15m"), (60, "share.1h"), (480, "share.8h")], selection: Binding(get: { vm.minutes }, set: { vm.minutes = $0; Task { await vm.make() } }))
            if let e = vm.error { Notice(verbatim: e, severity: .check) { Task { await vm.make() } } }
            qrArea
            Text("share.brightness").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
            Card(padding: Space.m) {
                ToggleRow(title: "qr.read", hint: nil, isOn: .constant(true), locked: true)
                Divider().overlay(Color.line)
                ToggleRow(title: "share.record_consult", hint: nil, isOn: Binding(get: { vm.allowRecord }, set: { vm.allowRecord = $0; Task { await vm.make() } }))
                Divider().overlay(Color.line)
                ToggleRow(title: "share.add_to_records", hint: nil, isOn: Binding(get: { vm.allowWrite }, set: { vm.allowWrite = $0; Task { await vm.make() } }))
            }
            Button(role: .destructive) { confirmRevoke = true } label: { Text("share.revoke") }.buttonStyle(SecondaryButtonStyle(tint: .stop)).accessibilityIdentifier("revoke-access")
            Text(vm.scanned.map { L.t("share.scanned_by", $0.granteeName ?? L.t("share.a_doctor")) } ?? L.t("share.nobody_scanned")).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted)
        }
        .confirmationDialog(Text("share.revoke.confirm"), isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("share.revoke", role: .destructive) { Haptic.rigid(); Task { await vm.revoke() } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("share.revoke.note") }
        .task {
            previousBrightness = UIScreen.main.brightness
            UIScreen.main.brightness = 1
            await vm.loadGrants()
            await vm.make()
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(4)); await vm.loadGrants() }
        }
        .onDisappear { UIScreen.main.brightness = previousBrightness }
    }

    @ViewBuilder private var qrArea: some View {
        if let img = vm.image, let c = vm.code {
            TimelineView(.periodic(from: .now, by: reduce ? 1 : 0.25)) { tl in
                let total = c.scanBefore.timeIntervalSince(vm.createdAt)
                let left = max(0, c.scanBefore.timeIntervalSince(tl.date))
                let expired = left <= 0
                VStack(spacing: Space.m) {
                    ZStack {
                        Circle().stroke(Color.neem100, lineWidth: 6)
                        Circle().trim(from: 0, to: reduce ? 1 : (total > 0 ? left / total : 0)).stroke(expired ? Color.unknown : Color.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(uiImage: img).interpolation(.none).resizable().scaledToFit().frame(width: 160, height: 160).padding(12)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 8)).blur(radius: expired ? 10 : 0)
                            .accessibilityIdentifier("qr-image")
                        if expired { Text("share.expired").font(.ui(17, .semibold)).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(Space.s).background(Color.paper.opacity(0.9), in: RoundedRectangle(cornerRadius: 8)).frame(width: 150) }
                    }
                    .frame(width: 262, height: 262).frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(L.t("share.qr.a11y", countdown(left))))
                    if expired {
                        Button { Task { await vm.make() } } label: { Text("share.make_new") }.buttonStyle(.primary)
                    } else {
                        Text(verbatim: countdown(left)).font(.data(28, .medium, relativeTo: .title)).foregroundStyle(Color.ink).frame(maxWidth: .infinity)
                        Text(L.t("share.expires_at", Fmt.time(c.scanBefore))).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted).frame(maxWidth: .infinity)
                    }
                }
                .onChange(of: Int(left)) { _, s in
                    for mark in [600, 60, 0] where s == mark && !announced.contains(mark) { announced.insert(mark); UIAccessibility.post(notification: .announcement, argument: mark == 0 ? L.t("share.expired") : L.t("share.qr.a11y", countdown(left))) }
                }
            }
        } else if vm.ended {
            VStack(spacing: Space.s) {
                Image(systemName: "lock.fill").font(.system(size: 32)).foregroundStyle(Color.muted)
                Text("share.ended").font(.display(24, relativeTo: .title2)).foregroundStyle(Color.ink)
                Button { Task { await vm.make() } } label: { Text("share.make_new") }.buttonStyle(.secondary)
            }.frame(maxWidth: .infinity).padding(Space.l)
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    private func countdown(_ s: TimeInterval) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}
