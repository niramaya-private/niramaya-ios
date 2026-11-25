import SwiftUI

struct LoginView: View {
    @Environment(Session.self) private var session
    @State private var identifier = ""
    @State private var code = ""
    @State private var sent = false
    @State private var demo = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScreenScroll {
            VStack(spacing: 6) {
                Image(systemName: "leaf.fill").font(.system(size: 44)).foregroundStyle(Color.neem)
                Text("app.name").font(.largeTitle.bold())
                Text("login.subtitle").font(.subheadline).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            }.padding(.top, 40)
            Card {
                if let n = session.notice { ErrorBanner(message: n) }
                if let error { ErrorBanner(message: error) }
                if !sent {
                    TextField("login.identifier", text: $identifier)
                        .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("identifier")
                    Button("login.send") { Task { await send() } }.buttonStyle(PrimaryButton())
                        .disabled(busy || identifier.trimmingCharacters(in: .whitespaces).count < 3).accessibilityIdentifier("send")
                } else {
                    Text(identifier).font(.subheadline).foregroundStyle(Color.muted)
                    TextField("login.code", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("code")
                        .onChange(of: code) { _, v in code = String(v.filter(\.isNumber).prefix(6)) }
                    if demo { Text("login.demo_hint").font(.caption).foregroundStyle(Color.muted) }
                    Button("login.verify") { Task { await verify() } }.buttonStyle(PrimaryButton())
                        .disabled(busy || code.count != 6).accessibilityIdentifier("verify")
                    Button("login.change") { sent = false; code = ""; error = nil }.font(.subheadline)
                }
            }
            Text("app.disclaimer").font(.caption).foregroundStyle(Color.muted).multilineTextAlignment(.center)
        }
        .task {
            if let id = Launch.value("-autologin") { identifier = id; await send(); if demo { await verify() } }
        }
    }

    private func send() async {
        busy = true; error = nil; session.notice = nil
        defer { busy = false }
        do {
            let r = try await session.requestOtp(identifier)
            sent = true
            if let c = r.devCode { code = c; demo = true }
        } catch { self.error = error.localizedDescription }
    }

    private func verify() async {
        busy = true; error = nil
        defer { busy = false }
        do { try await session.verify(identifier: identifier, code: code) } catch let e as APIError where e.code == "NOT_PATIENT" { sent = false; code = "" } catch { self.error = error.localizedDescription }
    }
}
