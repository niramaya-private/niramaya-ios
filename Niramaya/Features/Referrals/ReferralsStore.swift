import SwiftUI

struct ReferralTarget: Decodable, Hashable { let kind: String?; let id: String?; let name: String?; let specialty: String?; let contact: String? }
struct ReferralAttachment: Decodable, Hashable { let type: String?; let id: String?; let label: String? }
struct ReferralReply: Decodable, Hashable { let text: String?; let by: String?; let at: Date? }
struct ReferralEvent: Decodable, Hashable { let status: String?; let role: String?; let at: Date? }
struct ReferralConsent: Decodable, Hashable { let scopes: [String]?; let defaultAccessDays: Int?; let whatIsShared: [String]?; let who: String?; let externalNoAccess: Bool? }

/// A referral addressed from my doctor to another. Only I can let the other doctor see anything: accept, choose for how long, take it back.
struct Referral: Decodable, Identifiable, Hashable {
    let id: String
    let status: String
    let urgency: String?
    let reason: String?
    let note: String?
    let fromDoctor: CarePerson?
    let to: ReferralTarget?
    let attachments: [ReferralAttachment]?
    let accessDays: Int?
    let offerExpiresAt: Date?
    let grantExpiresAt: Date?
    let declinedBy: String?
    let declineReason: String?
    let reply: ReferralReply?
    let events: [ReferralEvent]?
    let createdAt: Date?
    let consent: ReferralConsent?

    /// A word and a style per state. A state the app does not know is a dashed Unknown.
    var tag: (text: String, style: StatusTag.Style) {
        switch status {
        case "sent": (L.t("ref.status.sent"), .dashed)
        case "patient_accepted": (L.t("ref.status.patient_accepted"), .outline)
        case "doctor_accepted": (L.t("ref.status.doctor_accepted"), .solid)
        case "completed": (L.t("ref.status.completed"), .solid)
        case "declined": (L.t(declinedBy == "doctor" ? "ref.status.declined_doctor" : "ref.status.declined_patient"), .outline)
        case "revoked": (L.t("ref.status.revoked"), .quiet)
        case "expired": (L.t("ref.status.expired"), .quiet)
        default: (L.t("state.unknown"), .quiet)
        }
    }
    var canRespond: Bool { status == "sent" }
    var canRevoke: Bool { status == "patient_accepted" || status == "doctor_accepted" }
    var isExternal: Bool { to?.kind == "external" }
    var toLine: String { [to?.name, isExternal ? to?.specialty : nil].compactMap { $0?.nilIfBlank }.joined(separator: ", ") }
    var urgencyText: String? { urgency.map { let k = "ref.urgency.\($0)"; let t = L.t(k); return t == k ? $0 : t } }

    /// Durations the patient can choose: never more than the doctor offered.
    var durationChoices: [Int] {
        let cap = accessDays ?? consent?.defaultAccessDays ?? 30
        return Array(Set([7, 14, 30, 60, 90].filter { $0 <= cap } + [cap])).sorted()
    }
}

private struct AcceptBody: Encodable { let access_days: Int }
private struct DeclineBody: Encodable { let reason: String? }

@Observable @MainActor
final class ReferralsStore {
    var items: [Referral] = []
    var loaded = false
    var error: String?
    var busy = false

    var waiting: Int { items.filter(\.canRespond).count }

    func load() async {
        do { items = try await APIClient.shared.get("/api/patients/me/referrals", as: [Referral].self).sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }; error = nil }
        catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    func detail(_ id: String) async -> Referral? { try? await APIClient.shared.get("/api/patients/me/referrals/\(id)", as: Referral.self) }

    func accept(_ r: Referral, days: Int) async throws {
        busy = true; defer { busy = false }
        let _: Referral = try await APIClient.shared.post("/api/patients/me/referrals/\(r.id)/accept", AcceptBody(access_days: days))
        Haptic.success(); await load()
    }

    func decline(_ r: Referral, reason: String) async throws {
        busy = true; defer { busy = false }
        let t = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let _: Referral = try await APIClient.shared.post("/api/patients/me/referrals/\(r.id)/decline", DeclineBody(reason: t.isEmpty ? nil : t))
        Haptic.light(); await load()
    }

    func revoke(_ r: Referral) async throws {
        busy = true; defer { busy = false }
        let _: Referral = try await APIClient.shared.post("/api/patients/me/referrals/\(r.id)/revoke")
        Haptic.rigid(); await load()
    }

    /// The letter, English or Hindi (the only two the API makes), in the language the app is in.
    func letter(_ r: Referral) async throws -> Data {
        try await APIClient.shared.bytes("/api/patients/me/referrals/\(r.id)/letter.pdf?lang=\(L.code == "hi" ? "hi" : "en")")
    }

    func reset() { items = []; loaded = false; error = nil }
}
