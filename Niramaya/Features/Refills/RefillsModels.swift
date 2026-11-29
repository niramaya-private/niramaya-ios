import Foundation

struct RefillMedicine: Decodable, Hashable { let id: String; let name: String; let generic: String?; let doseText: String?; let times: [String]? }
struct RefillRenewal: Decodable, Hashable { let status: String?; let number: String?; let statusKey: String? }

/// A refill request as the patient sees it. The safety result is the doctor's to read, so it is not decoded here.
struct RefillRequest: Decodable, Identifiable, Hashable {
    let id: String
    let status: String
    let statusKey: String?
    /// The API's own word (Sent, Approved, Declined, Cancelled). Older servers send none.
    let displayStatus: String?
    let reason: String?
    let doctorNote: String?
    let createdAt: Date
    let decidedAt: Date?
    let medicine: RefillMedicine
    let doctor: CarePerson?
    let renewal: RefillRenewal?

    var isOpen: Bool { status == "requested" }
    private var displayWord: String? { displayStatus?.lowercased().nilIfBlank.flatMap { ["sent", "approved", "declined", "cancelled"].contains($0) ? $0 : nil } }
    var statusText: String { displayWord.map { L.t("refill.disp.\($0)") } ?? L.t(statusKey ?? "care.refill.status.\(status)") }
    var tagStyle: StatusTag.Style {
        if let w = displayWord {
            switch w { case "sent": return .dashed; case "approved": return .solid; case "declined": return .outline; default: return .quiet }
        }
        switch status { case "requested": return .dashed; case "approved": return .solid; case "declined": return .outline; default: return .quiet }
    }
}

private struct RefillBody: Encodable { let medication_id: String; let doctor_id: String?; let reason: String? }

@Observable @MainActor
final class RefillsVM {
    var items: [RefillRequest] = []
    var loaded = false
    var error: String?
    var busy = false

    var openCount: Int { items.filter(\.isOpen).count }

    func load() async {
        do { items = try await APIClient.shared.get("/api/patients/me/refill-requests", as: [RefillRequest].self); error = nil }
        catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    func cancel(_ r: RefillRequest) async {
        busy = true; defer { busy = false }
        do { let _: RefillRequest = try await APIClient.shared.post("/api/patients/me/refill-requests/\(r.id)/cancel"); Haptic.success(); await load() }
        catch { self.error = error.careText; await load() }
    }

    /// Throws the API's error so the sheet can show it next to the form.
    func request(medicationId: String, doctorId: String?, reason: String) async throws {
        busy = true; defer { busy = false }
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let _: RefillRequest = try await APIClient.shared.post("/api/patients/me/refill-requests", RefillBody(medication_id: medicationId, doctor_id: doctorId, reason: trimmed.isEmpty ? nil : trimmed))
        Haptic.success()
        await load()
    }
}
