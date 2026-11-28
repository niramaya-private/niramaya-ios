import Foundation
import Observation

@Observable @MainActor
final class Session {
    var user: User?
    var ready = false
    var notice: String?
    /// Set when the server refused to renew the session (not when the person chose to sign out): the welcome cards show a calm "Please sign in again".
    var expired = false

    init() {
        Task { [weak self] in await APIClient.shared.setSignedOutHandler { [weak self] in Task { @MainActor in self?.sessionEnded() } } }
        Task { await restore() }
    }

    /// The server refused to renew the session: forget it and say so once on the welcome cards. Ignored when nobody is signed in.
    private func sessionEnded() {
        guard user != nil else { return }
        Keychain.remove("access"); Keychain.remove("refresh")
        user = nil; expired = true
        Task { await LocalData.wipe() }
    }

    func restore() async {
        if Launch.has("-signout") { Keychain.remove("access"); Keychain.remove("refresh") }
        #if DEBUG
        // Debug only: sign in with a one time code that was planted in the database. It never asks the server to send a code.
        if Keychain.get("access") == nil, let id = Launch.value("-signinid"), let code = Launch.value("-signincode") { try? await verify(identifier: id, code: code) }
        #endif
        if Keychain.get("access") != nil {
            do { user = try await APIClient.shared.get("/api/me", as: User.self) }
            catch let e as APIError where e.status == 401 {  // the saved session cannot be renewed
                Keychain.remove("access"); Keychain.remove("refresh"); expired = true
                await LocalData.wipe()
            } catch {}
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
        notice = nil
        await LocalData.wipe()
    }

    func setName(_ name: String) {
        if let u = user { user = User(id: u.id, identifier: u.identifier, role: u.role, name: name, preferredLanguage: u.preferredLanguage) }
    }

    func setLanguage(_ code: String) async {
        L.code = code
        guard user != nil else { return }  // signed out: the choice stays on this phone only
        try? await APIClient.shared.fire("PATCH", "/api/me", body: ["preferred_language": code])
    }
}
