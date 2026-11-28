import Foundation
import Observation

/// The patient's own profile as the API sends it. The server decides what is missing, what the BMI is and
/// which step of sign up comes next; the app only shows it. A missing figure is nil, which the screens show as Unknown.
struct PatientProfile: Decodable, Equatable {
    struct BMI: Decodable, Equatable { let value: Double; let band: String }
    struct Onboarding: Decodable, Equatable {
        let profileComplete: Bool; let healthPrompted: Bool; let notificationsPrompted: Bool
        let completed: Bool; let nextStep: String
    }
    let id: String
    let name: String?
    let age: Int?
    let sex: String?
    let heightCm: Double?
    let weightKg: Double?
    let bmi: BMI?
    let bloodGroup: String?
    let avatarSeed: String?
    let avatarGroup: String
    let onboarding: Onboarding
}

/// One field per request, so every wrong field gets its own message.
struct ProfilePatch: Encodable {
    var name: String?
    var age: Int?
    var sex: String?
    var heightCm: Double?
    var weightKg: Double?
    var avatarSeed: String?
    enum CodingKeys: String, CodingKey { case name, age, sex, heightCm = "height_cm", weightKg = "weight_kg", avatarSeed = "avatar_seed" }
}

/// Text for an error that reached the screen: offline gets the offline words, a known code its translation.
func friendlyError(_ error: Error) -> String {
    guard let e = error as? APIError else { return L.t("error.generic") }
    if e.code == "NETWORK_ERROR" || e.code == "SERVER_UNREACHABLE" { return L.t("login.error.offline") }
    return e.errorDescription ?? L.t("error.generic")
}

@Observable @MainActor
final class ProfileStore {
    enum Phase { case idle, loading, ready, failed }
    var phase: Phase = .idle
    var profile: PatientProfile?
    /// Set when the profile could not be fetched but this phone already knows the person finished sign up.
    private(set) var knownDone = false

    private func doneKey(_ userId: String) -> String { "onboardingDone.\(userId)" }

    var onboardingCompleted: Bool { Launch.has("-forceonb") ? false : (profile?.onboarding.completed ?? knownDone) }

    func load(userId: String) async {
        phase = .loading
        #if DEBUG
        if Launch.has("-apidown") { phase = .failed; return }
        #endif
        do {
            let p: PatientProfile = try await APIClient.shared.get("/api/patients/me/profile")
            profile = p
            if p.onboarding.completed { UserDefaults.standard.set(true, forKey: doneKey(userId)) }
            phase = .ready
        } catch {
            if (error as? APIError)?.status == 401 { phase = .idle; return }
            if UserDefaults.standard.bool(forKey: doneKey(userId)) { knownDone = true; phase = .ready }
            else { phase = .failed }
        }
    }

    func reset() { phase = .idle; profile = nil; knownDone = false }

    func patch(_ body: ProfilePatch) async throws {
        profile = try await APIClient.shared.call("PATCH", "/api/patients/me/profile", body: body)
    }

    /// step is "health", "notifications" or "complete".
    func mark(_ step: String, userId: String) async throws {
        profile = try await APIClient.shared.post("/api/patients/me/onboarding", ["step": step])
        if profile?.onboarding.completed == true { UserDefaults.standard.set(true, forKey: doneKey(userId)) }
    }
}
