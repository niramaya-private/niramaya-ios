import SwiftUI

/// The wordmark on the cream canvas, while the saved session is checked.
struct LaunchScreen: View {
    var body: some View {
        Text("app.name_dot")
            .font(.display(72, relativeTo: .largeTitle))
            .tracking(-72 * 0.03)
            .foregroundStyle(NirColor.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(NirColor.background)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("app.name"))
    }
}

enum AuthMode { case signIn, signUp }

/// Sign in and the first step of sign up are the same: a phone number or email, then a six digit code. A new
/// identity gets an account on its first code, and the app then asks for the details. Sign in: a phone number or email, then a six digit code. No password. The language menu is at the top.
struct LoginFlow: View {
    @Binding var mode: AuthMode
    var onBack: (() -> Void)?
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("lang") private var lang = "en"
    @State private var identifier = ""
    @State private var codeStep = Launch.open == "logincode"
    @State private var code = ""
    @State private var sent: OtpSent?
    @State private var busy = false
    @State private var error: String?
    @State private var errorKey: LocalizedStringKey?
    @State private var shakes = 0
    @State private var keyboardUp = false
    @State private var left = 0

    private var trimmed: String { identifier.trimmingCharacters(in: .whitespaces) }
    private var valid: Bool { trimmed.count >= 3 }
    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }
    private var signUp: Bool { mode == .signUp }
    private var progress: Int { codeStep ? (code.count >= 6 ? 4 : (code.count >= 3 ? 3 : 2)) : (valid ? 1 : 0) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topBar
                    if !keyboardUp {
                        CareFan(progress: progress, done: session.user != nil, width: 250, shake: shakes)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                            .padding(.bottom, 30)
                    }
                    header
                        .padding(.bottom, keyboardUp ? 18 : 28)
                        .riseIn(index: 1, delay: 0.1)
                    form
                        .riseIn(index: 2, delay: 0.1)
                    DisclaimerBar().padding(.top, 24)
                    Color.clear.frame(height: 24).id("end")
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 8)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1)) { keyboardUp = true }
                Task { try? await Task.sleep(for: .milliseconds(350)); withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.1)) { keyboardUp = false }
            }
        }
        .background(NirColor.background.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: codeStep)
        .sensoryFeedback(.error, trigger: shakes)
        .task {
            if Launch.open == "logincode" { identifier = "meera.nair@niramaya.demo"; sent = OtpSent(sent: true, expiresIn: 300, resendAfter: 24, devCode: nil); left = 24; return }
            if let id = Launch.value("-autologin") {
                identifier = id; await send()
                if Launch.has("-stopatcode") { return }
                if let c = sent?.devCode { try? await session.verify(identifier: id, code: c) }
            }
        }
        .task(id: codeStep) {
            guard codeStep else { return }
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if left > 0 { left -= 1 } }
        }
    }

    private var topBar: some View {
        HStack {
            if codeStep {
                Button { code = ""; error = nil; codeStep = false } label: { Label("common.back", systemImage: "chevron.left") }
                    .buttonStyle(.kitQuiet)
            } else if let onBack {
                Button { onBack() } label: { Label("common.back", systemImage: "chevron.left") }
                    .buttonStyle(.kitQuiet).accessibilityIdentifier("auth-back")
            }
            Spacer()
            if signUp { StepDots(current: 0, total: OnboardingFlow.total).padding(.trailing, 8) }
            Menu {
                ForEach(Config.languages, id: \.code) { l in Button(l.name) { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } }
            } label: {
                Label { Text(verbatim: langName) } icon: { Image(systemName: "globe") }
                    .font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                    .padding(.horizontal, 12).frame(minHeight: 32).background(NirColor.wash, in: Capsule())
                    .frame(minHeight: 44)
            }
            .accessibilityLabel(Text("login.language"))
        }
        .padding(.top, 4)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .leading) {
                Text(signUp ? "signup.title" : "app.name_dot").opacity(codeStep ? 0 : 1)
                Text("login.code.title").opacity(codeStep ? 1 : 0)
            }
            .font(.display(signUp ? 44 : 56, relativeTo: .largeTitle))
            .tracking(-(signUp ? 44 : 56) * 0.045)
            .foregroundStyle(NirColor.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .accessibilityAddTraits(.isHeader)
            Group {
                if codeStep { Text(L.t("login.code.sent_to", identifier)) } else { Text(signUp ? "signup.sub" : "login.welcome_sub") }
            }
            .font(.ui(17, relativeTo: .body))
            .foregroundStyle(NirColor.dim2)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let n = session.notice { Notice(verbatim: n, severity: .info) }
            if codeStep { codeForm } else { identifierForm }
            if let error { Notice(verbatim: error, severity: .info) }
        }
    }

    private var identifierForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            Field(label: "login.identifier", text: $identifier, prompt: "login.identifier.prompt", mono: false, keyboard: .emailAddress, error: errorKey, id: "identifier")
                .submitLabel(.continue)
                .onSubmit { if valid { Task { await send() } } }
            Button { Task { await send() } } label: { busyLabel("login.continue") }
                .buttonStyle(.kit(.primary, fullWidth: true))
                .disabled(!valid || busy)
                .accessibilityIdentifier("send")
            Text("login.hint")
                .font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                .fixedSize(horizontal: false, vertical: true)
            Button { withAnimation(.easeOut(duration: 0.2)) { mode = signUp ? .signIn : .signUp } } label: { Text(signUp ? "welcome.have_account" : "login.create_account") }
                .buttonStyle(.kitQuiet).accessibilityIdentifier("switch-mode")
        }
    }

    private var codeForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("login.code").font(.ui(13.5, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                CodeField(code: $code, sent: sent) { value in Task { await verify(value) } }
            }
            Button { Task { await verify(code) } } label: { busyLabel("login.verify") }
                .buttonStyle(.kit(.primary, fullWidth: true))
                .disabled(code.count != 6 || busy)
                .accessibilityIdentifier("verify")
            if sent?.devCode != nil {
                Text("login.demo_hint").font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            }
            if left > 0 {
                KitDataCaption(L.t("login.code.resend_in", left / 60, left % 60)).frame(minHeight: 44)
            } else {
                Button { Task { await send(stay: true) } } label: { Text("login.code.resend") }
                    .buttonStyle(.kitQuiet).disabled(busy)
            }
        }
    }

    private func busyLabel(_ key: LocalizedStringKey) -> some View {
        HStack(spacing: 10) {
            if busy { ProgressView().tint(NirColor.background) }
            Text(busy ? "login.wait" : key)
        }
        .frame(maxWidth: .infinity)
    }

    private func send(stay: Bool = false) async {
        busy = true; error = nil; errorKey = nil; session.notice = nil
        defer { busy = false }
        do {
            sent = try await session.requestOtp(trimmed)
            Haptic.light()
            left = sent?.resendAfter ?? 30
            if !stay { code = ""; codeStep = true; if let dev = sent?.devCode { code = dev } }
        } catch let e as APIError {
            shakes += 1
            if e.code == "NETWORK_ERROR" || e.code == "SERVER_UNREACHABLE" { errorKey = "login.error.offline" }
            else if e.status == 429 || e.code.contains("RATE") || e.code == "OTP_TOO_SOON" { errorKey = "login.error.rate" }
            else if e.code == "VALIDATION_ERROR" || e.code == "INVALID_IDENTIFIER" { errorKey = "login.error.invalid" }
            else { error = e.errorDescription }
        } catch { self.error = error.localizedDescription }
    }

    private func verify(_ value: String) async {
        guard value.count == 6, !busy else { return }
        busy = true; defer { busy = false }
        do { try await session.verify(identifier: trimmed, code: value) }
        catch let e as APIError {
            if e.code == "NOT_PATIENT" { codeStep = false; return }
            shakes += 1
            if e.code == "NETWORK_ERROR" { error = L.t("login.error.offline") }
            else if e.code == "OTP_LOCKED" || e.code == "OTP_EXPIRED" { error = e.errorDescription }
            else { error = L.t("login.code.wrong") }
            code = ""
        } catch {}
    }
}

/// Six boxes over a hidden number field. A full code is sent on its own, except the demo code,
/// which is filled in for the person to confirm.
private struct CodeField: View {
    @Binding var code: String
    let sent: OtpSent?
    let onComplete: (String) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) { ForEach(0..<6, id: \.self) { box($0) } }
                .accessibilityHidden(true)
                .overlay {
                    TextField("", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .autocorrectionDisabled()
                        .foregroundStyle(.clear)
                        .tint(.clear)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .focused($focused)
                        .accessibilityLabel(Text("login.code"))
                        .accessibilityIdentifier("code")
                }
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
            PasteButton(payloadType: String.self) { strings in
                let digits = String((strings.first ?? "").filter(\.isNumber).prefix(6))
                if !digits.isEmpty { code = digits }
            }
            .buttonBorderShape(.capsule)
            .tint(NirColor.ink)
        }
        .onChange(of: code) { _, new in
            let digits = String(new.filter(\.isNumber).prefix(6))
            if digits != new { code = digits }
            if digits.count == 6, sent?.devCode != digits { onComplete(digits) }
        }
        .task { if sent?.devCode == nil { focused = true } }
    }

    private func box(_ index: Int) -> some View {
        let chars = Array(code)
        let filled = index < chars.count
        let active = index == chars.count && focused
        return ZStack {
            RoundedRectangle(cornerRadius: NirRadius.sm, style: .continuous).fill(NirColor.surface)
            RoundedRectangle(cornerRadius: NirRadius.sm, style: .continuous)
                .strokeBorder(active ? NirColor.ink : NirColor.line, lineWidth: active ? 2 : 1)
            if filled {
                Text(String(chars[index])).font(.figure(26, relativeTo: .title)).foregroundStyle(NirColor.ink)
            }
        }
        .frame(maxWidth: 56)
        .aspectRatio(0.8, contentMode: .fit)
    }
}
