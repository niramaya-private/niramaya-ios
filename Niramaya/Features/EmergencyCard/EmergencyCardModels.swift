import Foundation

struct ECAllergy: Decodable, Hashable { let substance: String; let reaction: String?; let severity: String? }
struct ECCondition: Decodable, Hashable { let name: String; let since: String? }
struct ECMedicine: Decodable, Hashable { let name: String; let genericName: String?; let doseText: String?; let times: [String]? }
struct ECContact: Decodable, Hashable { let name: String; let phone: String }
struct ECKnown: Decodable, Hashable {
    let allergies: Bool?, conditions: Bool?, medicines: Bool?, bloodGroup: Bool?, emergencyContact: Bool?
}
struct ECLink: Decodable, Hashable { let enabled: Bool; let createdAt: Date?; let views30d: Int? }

/// The minimal card. `known.x` false means nothing is recorded, so the screen says Unknown, never "none".
struct EmergencyCardData: Decodable, Hashable {
    let bloodGroup: String?
    let allergies: [ECAllergy]
    let conditions: [ECCondition]
    let medicines: [ECMedicine]
    let emergencyContact: ECContact?
    let known: ECKnown?
    let version: String?
    let generatedAt: Date?
    let publicLink: ECLink?

    var knowsAllergies: Bool { known?.allergies ?? !allergies.isEmpty }
    var knowsConditions: Bool { known?.conditions ?? !conditions.isEmpty }
    var knowsMedicines: Bool { known?.medicines ?? !medicines.isEmpty }
}

struct ECLinkMade: Decodable { let urlPath: String; let token: String?; let createdAt: Date? }
struct ECContactSaved: Decodable { let emergencyContact: ECContact?; let bloodGroup: String? }

/// The last card this phone fetched, kept so it opens with no signal. It is health data, so it lives in a file with
/// complete file protection, outside backups, and is deleted on sign out. The public link address (a secret) lives in the Keychain.
enum EmergencyCache {
    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("emergency-card.json")
    }

    static func save(_ raw: Data) {
        var u = url
        try? raw.write(to: u, options: [.atomic, .completeFileProtection])
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
    }

    static func load() -> (card: EmergencyCardData, savedAt: Date)? {
        guard let d = try? Data(contentsOf: url), let env = try? JSON.decoder.decode(Envelope<EmergencyCardData>.self, from: d), let card = env.data else { return nil }
        let at = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        return (card, at ?? Date())
    }

    static func wipe() {
        try? FileManager.default.removeItem(at: url)
        Keychain.remove("emergencyLink")
    }
}

private struct ContactBody: Encodable { let name: String; let phone: String; let blood_group: String? }

@Observable @MainActor
final class EmergencyCardVM {
    var card: EmergencyCardData?
    var savedAt: Date?
    var fromCache = false
    var loaded = false
    var error: String?
    var busy = false
    /// The public address while this phone holds it: the API shows the token once, so it is kept in the Keychain.
    var linkURL: String? = Keychain.get("emergencyLink")

    static let bloodGroups = ["A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-"]

    func load(offline: Bool) async {
        if let c = EmergencyCache.load() { card = c.card; savedAt = c.savedAt; fromCache = true }
        guard !offline else { loaded = true; return }
        do {
            let raw = try await APIClient.shared.bytes("/api/patients/me/emergency-card")
            guard let env = try? JSON.decoder.decode(Envelope<EmergencyCardData>.self, from: raw), let fresh = env.data else { throw APIError(code: "BAD_RESPONSE", message: "", status: 200) }
            EmergencyCache.save(raw)
            card = fresh; savedAt = Date(); fromCache = false; error = nil
            if fresh.publicLink?.enabled != true { Keychain.remove("emergencyLink"); linkURL = nil }
        } catch { if Task.isCancelled { return }; self.error = card == nil ? error.careText : nil }
        loaded = true
    }

    func saveContact(name: String, phone: String, blood: String?) async -> Bool {
        busy = true; defer { busy = false }
        do { let _: ECContactSaved = try await APIClient.shared.call("PUT", "/api/patients/me/emergency-card/contact", body: ContactBody(name: name, phone: phone, blood_group: blood)); Haptic.success(); await load(offline: false); return true }
        catch { self.error = error.careText; return false }
    }

    func clearContact() async {
        busy = true; defer { busy = false }
        do { let _: Empty = try await APIClient.shared.delete("/api/patients/me/emergency-card/contact"); await load(offline: false) }
        catch { self.error = error.careText }
    }

    func turnOnLink() async {
        busy = true; defer { busy = false }
        do {
            let made: ECLinkMade = try await APIClient.shared.post("/api/patients/me/emergency-card/link")
            let full = URL(string: made.urlPath, relativeTo: Config.baseURL)?.absoluteURL.absoluteString ?? made.urlPath
            Keychain.set(full, for: "emergencyLink"); linkURL = full
            Haptic.success(); await load(offline: false)
        } catch { self.error = error.careText }
    }

    func revokeLink() async {
        busy = true; defer { busy = false }
        do {
            let _: Empty = try await APIClient.shared.delete("/api/patients/me/emergency-card/link")
            Keychain.remove("emergencyLink"); linkURL = nil
            Haptic.rigid(); await load(offline: false)
        } catch { self.error = error.careText }
    }
}

/// Display-only de-duplication: the same name, ignoring case and spaces, is shown once. The record itself is never changed.
enum Dedupe {
    static func severityRank(_ s: String?) -> Int {
        switch s?.lowercased() { case "severe", "critical", "high": 3; case "moderate", "medium": 2; case "mild", "low": 1; default: 0 }
    }
    static func by<T>(_ items: [T], key: (T) -> String, rank: (T) -> Int = { _ in 0 }) -> [T] {
        var out: [T] = []; var at: [String: Int] = [:]
        for it in items {
            let k = key(it).trimmingCharacters(in: .whitespaces).lowercased()
            if let i = at[k] { if rank(it) > rank(out[i]) { out[i] = it } } else { at[k] = out.count; out.append(it) }
        }
        return out
    }
}

extension EmergencyCardData {
    var shownAllergies: [ECAllergy] { Dedupe.by(allergies, key: \.substance, rank: { Dedupe.severityRank($0.severity) }) }
    var shownConditions: [ECCondition] { Dedupe.by(conditions, key: \.name) }
    var shownMedicines: [ECMedicine] { Dedupe.by(medicines, key: { [$0.name, $0.doseText ?? ""].joined(separator: " ") }) }
}
