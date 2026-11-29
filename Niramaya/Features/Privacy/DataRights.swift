import SwiftUI

struct DataExport: Decodable, Identifiable, Hashable {
    let id: String
    let status: String
    let createdAt: Date?
    let readyAt: Date?
    let expiresAt: Date?
    let sizeBytes: Int?
    let fileCount: Int?
    let error: String?
    let downloadPath: String?

    var tag: (key: String, style: StatusTag.Style) {
        switch status {
        case "queued", "running": ("export.status.preparing", .dashed)
        case "ready": (expired ? "export.status.expired" : "export.status.ready", expired ? .quiet : .solid)
        case "expired": ("export.status.expired", .quiet)
        case "failed": ("export.status.failed", .outline)
        default: ("state.unknown", .quiet)
        }
    }
    var expired: Bool { status == "expired" || (status == "ready" && (expiresAt.map { $0 < Date() } ?? false)) }
    var inProgress: Bool { status == "queued" || status == "running" }
    var canDownload: Bool { status == "ready" && !expired && downloadPath != nil }
}

struct ErasureRequest: Decodable, Hashable {
    let id: String
    let status: String
    let requestedAt: Date?
    let scheduledFor: Date?
    let cancelledAt: Date?
    let completedAt: Date?
    let canCancel: Bool?
    var isLive: Bool { status == "scheduled" || status == "running" }
}

private struct ErasureBody: Encodable { let confirm: String; let reason: String? }

@Observable @MainActor
final class DataRightsVM {
    var exports: [DataExport] = []
    var erasure: ErasureRequest?
    var loaded = false
    var error: String?
    var busy = false
    var shareURL: URL?

    var latest: DataExport? { exports.max { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) } }

    func loadExports() async {
        do { exports = try await APIClient.shared.get("/api/patients/me/exports", as: [DataExport].self); error = nil }
        catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    func requestExport() async {
        busy = true; defer { busy = false }
        shareURL = nil
        do { let _: DataExport = try await APIClient.shared.post("/api/patients/me/exports"); Haptic.success(); await loadExports() }
        catch { self.error = error.careText }
    }

    /// While a build runs, ask again every two seconds. It stops by itself when the build ends or the screen goes away.
    func poll() async {
        while !Task.isCancelled, latest?.inProgress == true {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { break }
            await loadExports()
        }
    }

    func download(_ e: DataExport) async {
        guard let path = e.downloadPath else { return }
        busy = true; defer { busy = false }
        do {
            let data = try await APIClient.shared.bytes(path)
            let name = "niramaya-data-\(Day.iso(Date())).zip"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            shareURL = url; Haptic.success(); error = nil
        } catch {
            self.error = error.careText
            if error.apiCode == "EXPORT_EXPIRED" { await loadExports() }
        }
    }

    func loadErasure() async {
        // The API answers `null` when nothing was ever requested, so the envelope is read here instead of through `get`.
        do {
            let raw = try await APIClient.shared.bytes("/api/patients/me/account-erasure")
            erasure = (try? JSON.decoder.decode(Envelope<ErasureRequest>.self, from: raw))?.data
            error = nil
        } catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    func requestErasure(reason: String) async {
        busy = true; defer { busy = false }
        let r = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        do { let made: ErasureRequest = try await APIClient.shared.post("/api/patients/me/account-erasure", ErasureBody(confirm: "ERASE", reason: r.isEmpty ? nil : r)); erasure = made; Haptic.warning(); error = nil }
        catch { self.error = error.careText }
    }

    func cancelErasure() async {
        busy = true; defer { busy = false }
        do { let done: ErasureRequest = try await APIClient.shared.delete("/api/patients/me/account-erasure"); erasure = done; Haptic.success(); error = nil }
        catch { self.error = error.careText; await loadErasure() }
    }

    func wipeFiles() {
        if let u = shareURL { try? FileManager.default.removeItem(at: u) }
        shareURL = nil
    }
}

/// Ask for everything Niramaya holds about me as a zip. It is built in the background; when it is ready it can be downloaded and shared for 24 hours.
struct DataExportView: View {
    @State private var vm = DataRightsVM()

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("export.title", subtitle: "export.sub", icon: "arrow.down.circle")
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.loadExports() } } }
            if !vm.loaded { SkeletonList(rows: 2) }
            else if let e = vm.latest {
                NirGroup {
                    AdaptiveStack(spacing: 8, alignment: .firstTextBaseline) {
                        Text(verbatim: e.createdAt.map { L.t("export.requested", Day.dateTime($0)) } ?? "\u{2013}").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                        Spacer(minLength: 4)
                        StatusTag(key: e.tag.key, e.tag.style)
                    }.padding(.vertical, 14)
                    if e.status == "ready" || e.status == "expired" {
                        FactRow(label: "export.size", value: e.sizeBytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) })
                        FactRow(label: "export.files", value: e.fileCount.map { "\($0)" }, mono: true)
                        FactRow(label: e.expired ? "export.expired_on" : "export.expires", value: e.expiresAt.map(Day.dateTime))
                    }
                    if e.status == "failed" { FactRow(label: "export.failed_reason", value: e.error.flatMap { $0.isEmpty ? nil : $0 }) }
                    if e.canDownload {
                        if let url = vm.shareURL {
                            ShareLink(item: url) { Label("export.share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }.foregroundStyle(NirColor.accent)
                        } else {
                            Button { Task { await vm.download(e) } } label: { Label("export.download", systemImage: "arrow.down.circle").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                                .buttonStyle(.plain).foregroundStyle(NirColor.accent).disabled(vm.busy).accessibilityIdentifier("export-download")
                        }
                    }
                }
            } else if vm.error == nil { NirGroup { EmptyState("export.empty").padding(.vertical, 8) } }
            if vm.latest?.inProgress != true {
                Button { Task { await vm.requestExport() } } label: { Text(vm.latest == nil ? "export.request" : "export.request_again").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).disabled(vm.busy).accessibilityIdentifier("export-request")
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await vm.loadExports(); await vm.poll() }
        .refreshable { await vm.loadExports() }
        .onDisappear { vm.wipeFiles() }
    }
}

/// Ask to erase the account: type ERASE, see the date it happens, cancel any time before it.
struct ErasureView: View {
    @State private var vm = DataRightsVM()
    @State private var typed = ""
    @State private var reason = ""

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("erase.title", subtitle: "erase.sub", icon: "trash")
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.loadErasure() } } }
            if !vm.loaded { SkeletonList(rows: 2) }
            else if let r = vm.erasure, r.isLive {
                NirGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        StatusTag(key: r.status == "running" ? "erase.status.running" : "erase.status.scheduled", .dashed)
                        NirFigure(value: r.scheduledFor.map(Day.long), caption: "erase.on", scale: .large)
                        if let d = r.scheduledFor { Text(verbatim: L.plural("erase.days_left", max(0, Calendar.current.dateComponents([.day], from: Date(), to: d).day ?? 0))).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                    }.padding(.vertical, 14)
                    if r.canCancel == true {
                        Button { Task { await vm.cancelErasure() } } label: { Text("erase.cancel").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }
                            .buttonStyle(.plain).foregroundStyle(NirColor.accent).disabled(vm.busy).accessibilityIdentifier("erase-cancel")
                    }
                }
            } else {
                if let r = vm.erasure, r.status == "cancelled" { StatusTag(key: "erase.status.cancelled", .quiet) }
                Field(label: "erase.type", text: $typed, id: "erase-confirm")
                MultilineField(label: "erase.reason", text: $reason, limit: 300, minHeight: 64)
                Button(role: .destructive) { Task { await vm.requestErasure(reason: reason) } } label: { Text("erase.request").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.destructive, fullWidth: true)).disabled(typed != "ERASE" || vm.busy).accessibilityIdentifier("erase-request")
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await vm.loadErasure() }
        .refreshable { await vm.loadErasure() }
    }
}
