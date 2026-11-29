import SwiftUI
import CoreImage.CIFilterBuiltins

@Observable @MainActor
final class QRVM {
    /// Least access by default: the code lets a clinician read, nothing more, for the shortest time.
    /// Nothing is created (no QR, no audit row) until the patient taps Show my QR code.
    var allowWrite = false
    var allowRecord = false
    var minutes = 15
    var code: QRCode?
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
            code = c; image = Self.render(c.qrString)
            await loadGrants()
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    func revoke() async {
        do {
            try? await APIClient.shared.fire("DELETE", "/api/patients/me/qr", body: Optional<Empty>.none)
            await loadGrants()
            for g in grants where g.active && g.source == "qr" { try await APIClient.shared.fire("DELETE", "/api/patients/me/access-grants/\(g.id)", body: Optional<Empty>.none) }
            code = nil; image = nil; ended = true
            await loadGrants()
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }

    func loadGrants() async { grants = (try? await APIClient.shared.get("/api/patients/me/access-grants", as: [Grant].self)) ?? grants }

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

/// Bottom sheet. Opening it creates nothing: pick what the clinician may do and for how long, then tap Show my QR code.
/// The code screen has the code on a white tile, a real countdown to the expiry the API returned, what was granted,
/// and any clinician who scanned.
struct ShareSheet: View {
    /// The screen of the foreground window scene (UIScreen.main is deprecated).
    static var screen: UIScreen? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first }
    @State private var vm = QRVM()
    @State private var previousBrightness: CGFloat = ShareSheet.screen?.brightness ?? 0.5
    @State private var confirmRevoke = false
    @State private var announced: Set<Int> = []

    var body: some View {
        NirSheet(title: "share.title") {
            if let c = vm.code, let img = vm.image { codeScreen(c, img) } else { setupScreen }
            connections
        }
        .confirmationDialog(Text("share.revoke.confirm"), isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("share.revoke", role: .destructive) { Haptic.rigid(); Task { await vm.revoke() } }
            Button("common.cancel", role: .cancel) {}
        } message: { Text("share.revoke.note") }
        .task {
            previousBrightness = Self.screen?.brightness ?? 0.5
            #if DEBUG
            if Launch.has("-qrmake") { await vm.make() }
            if Launch.has("-qrrevoke") { await vm.make(); try? await Task.sleep(for: .seconds(2)); await vm.revoke() }
            #endif
            await vm.loadGrants()
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(3)); await vm.loadGrants() }
        }
        .onChange(of: vm.code?.qrString) { _, s in Self.screen?.brightness = s == nil ? previousBrightness : 1 }
        .onDisappear { Self.screen?.brightness = previousBrightness }
    }

    // MARK: before a code exists

    private var setupScreen: some View {
        VStack(alignment: .leading, spacing: 18) {
            if vm.ended { Notice("share.revoked", severity: .info) }
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.make() } } }
            HStack(spacing: 14) {
                IconTile(symbol: "qrcode", size: 52)
                Text("share.setup.sub").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader("qr.choose")
                PageSection(index: 0) {
                    scopeToggle("eye", "qr.read", isOn: .constant(true), locked: true)
                    scopeToggle("mic", "share.record_consult", isOn: $vm.allowRecord)
                    scopeToggle("square.and.pencil", "share.add_to_records", isOn: $vm.allowWrite)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader("qr.duration")
                ChipTabs(options: [(15, "share.15m"), (60, "share.1h"), (480, "share.8h")], selection: $vm.minutes)
            }
            Button { Haptic.light(); Task { await vm.make() } } label: {
                if vm.busy { ProgressView().tint(NirColor.onAccent) } else { Text("qr.show") }
            }
            .buttonStyle(.kit(.primary, fullWidth: true)).disabled(vm.busy).accessibilityIdentifier("qr-create")
        }
    }

    // MARK: the code

    private func codeScreen(_ c: QRCode, _ img: UIImage) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let left = max(0, c.scanBefore.timeIntervalSince(tl.date))
            let expired = left <= 0
            VStack(alignment: .leading, spacing: 18) {
                tile(img, expired: expired, left: left)
                if expired {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("share.expired").font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink)
                        Text(verbatim: Fmt.time(c.scanBefore)).font(.figure(14, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    }
                    Button { vm.code = nil; vm.image = nil } label: { Text("share.make_new") }
                        .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("qr-new")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: countdown(left)).font(.figure(40, relativeTo: .largeTitle)).foregroundStyle(NirColor.ink)
                            .accessibilityLabel(Text(L.t("share.qr.a11y", spokenCountdown(left)))).accessibilityIdentifier("qr-countdown")
                        Text(verbatim: L.t("share.expires_at", Fmt.time(c.scanBefore))).font(.ui(14, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(NirColor.wash)
                                Capsule().fill(left < 60 ? NirColor.amber : NirColor.accent).frame(width: g.size.width * min(1, left / Double(max(1, c.accessMinutes * 60))))
                            }
                        }.frame(height: 6).padding(.top, 6).accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader("share.allowed")
                    WrapLayout(spacing: 8) {
                        scopeChip("qr.read", on: c.scopes.contains("read"))
                        scopeChip("share.record_consult", on: c.scopes.contains("record"))
                        scopeChip("share.add_to_records", on: c.scopes.contains("write"))
                        Label(Self.durationText(c.accessMinutes), systemImage: "clock").font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                            .padding(.horizontal, 12).frame(minHeight: 36).background(NirColor.wash, in: Capsule())
                    }
                }
                Button(role: .destructive) { confirmRevoke = true } label: { Text("share.revoke") }
                    .buttonStyle(.kit(.destructive, fullWidth: true)).accessibilityIdentifier("revoke-access")
            }
            .onChange(of: Int(left)) { _, s in
                for mark in [600, 60, 0] where s == mark && !announced.contains(mark) {
                    announced.insert(mark)
                    UIAccessibility.post(notification: .announcement, argument: mark == 0 ? L.t("share.expired") : L.t("share.qr.a11y", spokenCountdown(left)))
                }
            }
        }
    }

    private func tile(_ img: UIImage, expired: Bool, left: TimeInterval) -> some View {
        let side = QRVM.points(for: img, fitting: 296)
        return ZStack {
            Image(uiImage: img).interpolation(.none).resizable().frame(width: side, height: side)
                .opacity(expired ? 0.08 : 1)
                .accessibilityIdentifier("qr-image")
            if expired { Image(systemName: "xmark").font(.system(size: 36, weight: .light)).foregroundStyle(NirColor.dim2).accessibilityHidden(true) }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color.white, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(expired ? L.t("share.expired") : L.t("share.qr.a11y", spokenCountdown(left))))
        .accessibilityAddTraits(.isImage)
    }

    private func scopeToggle(_ icon: String, _ key: LocalizedStringKey, isOn: Binding<Bool>, locked: Bool = false) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: icon, size: 40)
            Text(key).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Toggle("", isOn: isOn).labelsHidden().tint(NirColor.accent).disabled(locked).accessibilityLabel(Text(key))
                .onChange(of: isOn.wrappedValue) { _, _ in Haptic.selection() }
        }.padding(.vertical, 8).frame(minHeight: 60)
    }

    private func scopeChip(_ key: LocalizedStringKey, on: Bool) -> some View {
        Label { Text(key).font(.ui(14, .uiStrong, relativeTo: .subheadline)).lineLimit(2) } icon: { Image(systemName: on ? "checkmark" : "minus").font(.system(size: 11, weight: .heavy)) }
            .foregroundStyle(on ? NirColor.onAccent : NirColor.dim2).padding(.horizontal, 12).frame(minHeight: 36)
            .background(on ? NirColor.accent : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Color.clear : NirColor.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            .accessibilityElement(children: .combine).accessibilityValue(Text(on ? "qr.allowed" : "qr.not_allowed"))
    }

    private func scopeRow(_ key: LocalizedStringKey, on: Bool) -> some View {
        HStack(spacing: 10) {
            Text(key).font(.ui(15, .uiMedium, relativeTo: .body)).foregroundStyle(on ? NirColor.ink : NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(NirColor.accent) }
            else { Image(systemName: "minus").font(.system(size: 13, weight: .bold)).foregroundStyle(NirColor.dim) }
        }
        .padding(.vertical, 4).frame(minHeight: 44)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(on ? "qr.allowed" : "qr.not_allowed"))
    }

    // MARK: who scanned

    @ViewBuilder private var connections: some View {
        let active = vm.grants.filter { $0.active }
        if !active.isEmpty {
            PageSection(title: "share.connections", index: 0) {
                ForEach(active) { g in
                    RichRow(icon: "person.text.rectangle", title: Text(verbatim: g.granteeName ?? L.t("share.a_doctor")),
                            subtitle: Text(verbatim: g.scopes.map(Self.scopeName).joined(separator: ", ") + " \u{00B7} " + L.t("share.until") + " " + Day.dateTime(g.expiresAt)), chevron: false)
                }
            }
        } else if vm.code != nil {
            Text("share.nobody_scanned").font(.ui(14, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
        }
    }

    static func scopeName(_ s: String) -> String {
        switch s { case "read": L.t("share.scope.read"); case "write": L.t("share.scope.write"); case "record": L.t("share.scope.record"); default: s }
    }
    static func durationText(_ minutes: Int) -> String {
        switch minutes { case 15: L.t("share.15m"); case 60: L.t("share.1h"); case 480: L.t("share.8h"); default: L.t("qr.minutes", minutes) }
    }

    private func countdown(_ s: TimeInterval) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
    private func spokenCountdown(_ s: TimeInterval) -> String { Duration.seconds(Int(s)).formatted(.units(allowed: [.minutes, .seconds], width: .wide)) }
}
