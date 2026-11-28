import SwiftUI

/// A person the patient invited. Scopes are only doses, appointments and messages.
struct CaregiverLink: Decodable, Identifiable, Hashable {
    let id: String
    let status: String
    let caregiverName: String?
    let identifierMasked: String?
    let label: String?
    let scopes: [String]
    let expiresAt: Date?
    let acceptedAt: Date?
    let revokedAt: Date?
    let lastAccessAt: Date?

    var expired: Bool { status == "active" && (expiresAt.map { $0 < Date() } ?? false) }
    var title: String { plainText(label)?.nilIfBlank ?? caregiverName ?? identifierMasked ?? "\u{2013}" }
    var tag: (key: String, style: StatusTag.Style) {
        if expired { return ("cg.status.expired", .quiet) }
        switch status {
        case "invited": return ("cg.status.invited", .dashed)
        case "active": return ("cg.status.active", .solid)
        case "revoked": return ("cg.status.revoked", .quiet)
        case "declined": return ("cg.status.declined", .quiet)
        default: return ("state.unknown", .quiet)
        }
    }
    var canRevoke: Bool { status == "invited" || (status == "active" && !expired) }
}

extension String { var nilIfBlank: String? { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self } }

struct CaregiverInviteMade: Decodable { let id: String; let status: String?; let scopes: [String]; let expiresAt: Date?; let inviteCode: String }
struct CaregiverAccessEvent: Decodable, Identifiable { let when: Date; let caregiverName: String?; let what: String?; let allowed: Bool?
    var id: String { "\(when.timeIntervalSince1970)-\(what ?? "")" } }
struct CaregiverAccessLog: Decodable { let events: [CaregiverAccessEvent] }

/// An invite addressed to me, or a link I accepted: who the patient is, what I may see, until when.
struct CaregiverInvite: Decodable, Identifiable, Hashable { let id: String; let patientName: String?; let scopes: [String]; let expiresAt: Date?; let label: String? }
struct CaregiverPatient: Decodable, Identifiable, Hashable { let linkId: String; let patientName: String?; let scopes: [String]; let expiresAt: Date?; let label: String?; var id: String { linkId } }
struct CGDose: Decodable, Identifiable { let name: String; let doseText: String?; let scheduledAt: Date; let actedAt: Date?; let status: String; var id: String { name + scheduledAt.description } }
struct CGAppointment: Decodable, Identifiable { let startsAt: Date; let status: String; let reason: String?; let doctorName: String?; var id: String { startsAt.description + (doctorName ?? "") } }
struct CGMessage: Decodable, Identifiable { let title: String?; let body: String?; let kind: String?; let sentAt: Date?; let from: String?; var id: String { (sentAt?.description ?? "") + (title ?? "") } }

private struct InviteBody: Encodable { let identifier: String?; let label: String?; let scopes: [String]; let days: Int }
private struct CodeBody: Encodable { let code: String }

@Observable @MainActor
final class CaregiverStore {
    var links: [CaregiverLink] = []
    var log: [CaregiverAccessEvent] = []
    var invites: [CaregiverInvite] = []
    var patients: [CaregiverPatient] = []
    var loaded = false
    var error: String?

    /// More shows the "looking after" row only when there is something to show.
    var isCaregiver: Bool { !patients.isEmpty || !invites.isEmpty }

    func loadMine() async {
        do { links = try await APIClient.shared.get("/api/patients/me/caregivers", as: [CaregiverLink].self); error = nil }
        catch { if Task.isCancelled { return }; self.error = error.careText }
        log = (try? await APIClient.shared.get("/api/patients/me/caregivers/access-log", as: CaregiverAccessLog.self))?.events ?? log
        loaded = true
    }

    func loadCaring() async {
        if let p = try? await APIClient.shared.get("/api/caregiver/patients", as: [CaregiverPatient].self) { patients = p }
        if let i = try? await APIClient.shared.get("/api/caregiver/invites", as: [CaregiverInvite].self) { invites = i }
    }

    func invite(identifier: String, label: String, scopes: [String], days: Int) async throws -> CaregiverInviteMade {
        let id = identifier.trimmingCharacters(in: .whitespaces), l = label.trimmingCharacters(in: .whitespaces)
        let made: CaregiverInviteMade = try await APIClient.shared.post("/api/patients/me/caregivers", InviteBody(identifier: id.isEmpty ? nil : id, label: l.isEmpty ? nil : l, scopes: scopes, days: days))
        Haptic.success(); await loadMine()
        return made
    }

    func revoke(_ l: CaregiverLink) async {
        do { try await APIClient.shared.fire("DELETE", "/api/patients/me/caregivers/\(l.id)", body: Optional<Empty>.none); Haptic.rigid() }
        catch { self.error = error.careText }
        await loadMine()
    }

    func answer(_ i: CaregiverInvite, accept: Bool) async -> String? {
        do { let _: CaregiverInvite? = try await APIClient.shared.post("/api/caregiver/invites/\(i.id)/\(accept ? "accept" : "decline")"); await loadCaring(); return nil }
        catch { return error.careText }
    }

    func redeem(_ code: String) async -> String? {
        do { let _: CaregiverInvite = try await APIClient.shared.post("/api/caregiver/invites/redeem", CodeBody(code: code.trimmingCharacters(in: .whitespaces).uppercased())); Haptic.success(); await loadCaring(); return nil }
        catch { return error.careText }
    }

    func reset() { links = []; log = []; invites = []; patients = []; loaded = false; error = nil }
}
