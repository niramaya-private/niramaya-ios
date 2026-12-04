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

    /// One pixel per module with a 4 module white quiet zone, so the view can scale it by a whole number with no smoothing.
    /// Short code (NP1: plus 10 characters, 14 in all) at error correction H is a version 2, 25 by 25 module symbol. Version 1 has no
    /// alignment pattern and the quirc decoder on the desk device read it far less reliably in the off-board model (spec 0028).
    static let quietModules = 4
    static func render(_ s: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator(); f.message = Data(s.utf8); f.correctionLevel = "H"
        guard let out = f.outputImage, let full = CIContext().createCGImage(out, from: out.extent) else { return nil }
        // CoreImage adds a one module border of its own, cut it so the quiet zone below is exactly 4 modules
        guard let cg = full.cropping(to: CGRect(x: 1, y: 1, width: full.width - 2, height: full.height - 2)) else { return nil }
        let n = cg.width, side = n + 2 * quietModules
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { r in
            UIColor.white.setFill(); r.fill(CGRect(x: 0, y: 0, width: side, height: side))
            r.cgContext.interpolationQuality = .none
            r.cgContext.translateBy(x: 0, y: CGFloat(side)); r.cgContext.scaleBy(x: 1, y: -1)   // CGImage draws bottom up
            r.cgContext.draw(cg, in: CGRect(x: quietModules, y: quietModules, width: n, height: n))
        }
    }
    /// Points per module: a whole number, so every module is a crisp block of whole pixels on 2x and 3x screens.
    static func points(for img: UIImage, fitting width: CGFloat) -> CGFloat { max(4, floor(width / img.size.width)) * img.size.width }
}

/// Bottom sheet: pick how long, show the code in a draining ring, revoke. Brightness goes to full while open.
struct ShareSheet: View {
    /// The screen of the foreground window scene (UIScreen.main is deprecated).
    static var screen: UIScreen? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first }
    @State private var vm = QRVM()
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var previousBrightness: CGFloat = ShareSheet.screen?.brightness ?? 0.5
    @State private var confirmRevoke = false
    @State private var announced: Set<Int> = []

    var body: some View {
        NirSheet(title: "share.title") {
            Text("share.for_how_long").font(.ui(13, .uiMedium)).foregroundStyle(NirColor.dim2)
            Segments(options: [(15, "share.15m"), (60, "share.1h"), (480, "share.8h")], selection: Binding(get: { vm.minutes }, set: { vm.minutes = $0; Task { await vm.make() } }))
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.make() } } }
            qrArea
            Text("share.brightness").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
            Card(padding: 12) {
                ToggleRow(title: "qr.read", hint: nil, isOn: .constant(true), locked: true)
                KitHairline()
                ToggleRow(title: "share.record_consult", hint: nil, isOn: Binding(get: { vm.allowRecord }, set: { vm.allowRecord = $0; Task { await vm.make() } }))
                KitHairline()
                ToggleRow(title: "share.add_to_records", hint: nil, isOn: Binding(get: { vm.allowWrite }, set: { vm.allowWrite = $0; Task { await vm.make() } }))
            }
            Button(role: .destructive) { confirmRevoke = true } label: { Text("share.revoke") }.buttonStyle(.kit(.destructive, fullWidth: true)).accessibilityIdentifier("revoke-access")
            Text(vm.scanned.map { L.t("share.scanned_by", $0.granteeName ?? L.t("share.a_doctor")) } ?? L.t("share.nobody_scanned")).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
        }
        .confirmationDialog(Text("share.revoke.confirm"), isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("share.revoke", role: .destructive) { Haptic.rigid(); Task { await vm.revoke() } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("share.revoke.note") }
        .task {
            previousBrightness = Self.screen?.brightness ?? 0.5
            Self.screen?.brightness = 1
            await vm.loadGrants()
            await vm.make()
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(4)); await vm.loadGrants() }
        }
        .onDisappear { Self.screen?.brightness = previousBrightness }
    }

    @ViewBuilder private var qrArea: some View {
        if let img = vm.image, let c = vm.code {
            TimelineView(.periodic(from: .now, by: reduce ? 1 : 0.25)) { tl in
                let total = c.scanBefore.timeIntervalSince(vm.createdAt)
                let left = max(0, c.scanBefore.timeIntervalSince(tl.date))
                let expired = left <= 0
                VStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(NirColor.wash, lineWidth: 6)
                        Circle().trim(from: 0, to: reduce ? 1 : (total > 0 ? left / total : 0)).stroke(expired ? NirColor.dim : NirColor.ink, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                        let side = QRVM.points(for: img, fitting: 208)
                        Image(uiImage: img).interpolation(.none).resizable().frame(width: side, height: side)
                            .blur(radius: expired ? 10 : 0)
                            .accessibilityIdentifier("qr-image")
                        if expired { Text("share.expired").font(.ui(17, .uiStrong)).foregroundStyle(NirColor.ink).multilineTextAlignment(.center).padding(8).background(NirColor.background.opacity(0.9), in: RoundedRectangle(cornerRadius: 8)).frame(width: 150) }
                    }
                    .frame(width: 304, height: 304).frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(L.t("share.qr.a11y", countdown(left))))
                    if expired {
                        Button { Task { await vm.make() } } label: { Text("share.make_new") }.buttonStyle(.kit(.primary, fullWidth: true))
                    } else {
                        Text(verbatim: countdown(left)).font(.figure(28, relativeTo: .title)).foregroundStyle(NirColor.ink).frame(maxWidth: .infinity)
                        Text(L.t("share.expires_at", Fmt.time(c.scanBefore))).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).frame(maxWidth: .infinity)
                    }
                }
                .onChange(of: Int(left)) { _, s in
                    for mark in [600, 60, 0] where s == mark && !announced.contains(mark) { announced.insert(mark); UIAccessibility.post(notification: .announcement, argument: mark == 0 ? L.t("share.expired") : L.t("share.qr.a11y", countdown(left))) }
                }
            }
        } else if vm.ended {
            VStack(spacing: 8) {
                Image(systemName: "lock.fill").font(.system(size: 32)).foregroundStyle(NirColor.dim2)
                Text("share.ended").font(.display(24, relativeTo: .title2)).foregroundStyle(NirColor.ink)
                Button { Task { await vm.make() } } label: { Text("share.make_new") }.buttonStyle(.kit(.secondary, fullWidth: true))
            }.frame(maxWidth: .infinity).padding(16)
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    private func countdown(_ s: TimeInterval) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
}
