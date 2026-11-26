import Foundation
import Observation

@Observable @MainActor
final class Session {
    var user: User?
    var ready = false
    var notice: String?

    init() {
        Task { await APIClient.shared.setSignedOutHandler { [weak self] in Task { @MainActor in self?.user = nil } } }
        Task { await restore() }
    }

    func restore() async {
        if Launch.has("-signout") { Keychain.remove("access"); Keychain.remove("refresh") }
        #if DEBUG
        // Debug only: sign in with a one time code that was planted in the database. It never asks the server to send a code.
        if Keychain.get("access") == nil, let id = Launch.value("-signinid"), let code = Launch.value("-signincode") { try? await verify(identifier: id, code: code) }
        #endif
        if Keychain.get("access") != nil {
            user = try? await APIClient.shared.get("/api/me", as: User.self)
            if let u = user, u.role != "patient" { await signOut(); notice = L.t("login.not_patient") }
        }
        if let u = user { L.code = Config.languages.contains { $0.code == L.code } ? L.code : u.preferredLanguage }
        #if DEBUG
        if let l = Launch.value("-lang") { L.code = l; UserDefaults.standard.set(l, forKey: "lang") }
        #endif
        ready = true
    }

    func requestOtp(_ identifier: String) async throws -> OtpSent {
        try await APIClient.shared.post("/api/auth/otp/request", ["identifier": identifier], auth: false)
    }

    func verify(identifier: String, code: String) async throws {
        let pair: TokenPair = try await APIClient.shared.post("/api/auth/otp/verify", ["identifier": identifier, "code": code], auth: false)
        guard pair.user?.role == "patient" else {
            notice = L.t("login.not_patient")
            throw APIError(code: "NOT_PATIENT", message: "", status: 403)
        }
        Keychain.set(pair.accessToken, for: "access")
        Keychain.set(pair.refreshToken, for: "refresh")
        user = pair.user
        notice = nil
    }

    func signOut() async {
        if let rt = Keychain.get("refresh") { try? await APIClient.shared.fire("POST", "/api/auth/logout", body: ["refresh_token": rt], auth: false) }
        Keychain.remove("access"); Keychain.remove("refresh")
        user = nil
    }

    func setName(_ name: String) {
        if let u = user { user = User(id: u.id, identifier: u.identifier, role: u.role, name: name, preferredLanguage: u.preferredLanguage) }
    }

    func setLanguage(_ code: String) async {
        L.code = code
        try? await APIClient.shared.fire("PATCH", "/api/me", body: ["preferred_language": code])
    }
}
