import SwiftUI

enum AuthMode { case signIn, signUp }

/// The mascot on the auth screens. It reacts: it watches while you type, thinks while a code is sent or checked, looks
/// concerned when something went wrong and hops happily when sign in worked.
struct AuthMascot: View {
    enum Mood { case calm, typing, working, concerned, happy }
    var mood: Mood = .calm
    var size: CGFloat = 40
    @State private var engine = NirmayaMascotEngine()

    var body: some View {
        NirmayaMascotView(size: size, engine: engine) {
            switch mood {
            case .calm: OrbSignal(state: .idle)
            case .typing: OrbSignal(state: .idle, isTyping: true)
            case .working: OrbSignal(state: .thinking)
            case .concerned: OrbSignal(state: .error)
            case .happy: OrbSignal(state: .speaking, agentLevel: 0.9)
            }
        }
        .frame(width: size * 1.55, height: size * 1.55)
        .accessibilityHidden(true)
    }
}

/// Sign in and the first step of sign up are the same: a phone number or email, then a six digit code. A new
/// identity gets an account on its first code, and the app then asks for the details. No password.
/// The top bar is the same on every auth page: back, progress dots (sign up) and the language menu.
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
    private var mood: AuthMascot.Mood {
        if session.user != nil { return .happy }
        if busy { return .working }
        if error != nil || errorKey != nil { return .concerned }
        return codeStep || !identifier.isEmpty ? .typing : .calm
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    topBar
                    if !keyboardUp {
                        banner.padding(.top, 8).padding(.bottom, 22)
                    }
                    header
                        .padding(.top, keyboardUp ? 8 : 0)
                        .padding(.bottom, 22)
                        .riseIn(index: 1, delay: 0.05)
                    form
                        .riseIn(index: 2, delay: 0.05)
                    Color.clear.frame(height: 24).id("end")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { keyboardUp = true }
                Task { try? await Task.sleep(for: .milliseconds(350)); withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { keyboardUp = false }
            }
        }
        .background(NirColor.background.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: codeStep)
        .sensoryFeedback(.error, trigger: shakes)
        .sensoryFeedback(.success, trigger: session.user?.id)
        .task {
            if Launch.open == "logincode" { identifier = "meera.nair@niramaya.demo"; sent = OtpSent(sent: true, expiresIn: 300, resendAfter: 24, devCode: nil); left = 24; return }
            if Launch.has("-wrongcode") { identifier = "meera.nair@niramaya.demo"; sent = OtpSent(sent: true, expiresIn: 300, resendAfter: 0, devCode: nil); codeStep = true; error = L.t("login.code.wrong"); return }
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

    // MARK: top bar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                if codeStep { code = ""; error = nil; codeStep = false } else { onBack?() }
            } label: { Label("common.back", systemImage: "chevron.left") }
                .buttonStyle(.kitQuiet).accessibilityIdentifier("auth-back")
                .opacity(codeStep || onBack != nil ? 1 : 0).disabled(!(codeStep || onBack != nil))
            Spacer()
            if signUp { StepDots(current: 0, total: OnboardingFlow.total) }
            Spacer()
            LanguageMenu(lang: $lang, name: langName)
        }
        .padding(.top, 4)
    }

    /// A photograph from the clinic, the same family as the welcome cards. Hidden while the keyboard is up.
    private var banner: some View {
        Color.clear
            .frame(height: 150)
            .overlay { Image("AuthClinic").resizable().scaledToFill() }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
            .accessibilityHidden(true)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 10) {
                Text(codeStep ? "login.code.title" : (signUp ? "signup.title" : "login.title"))
                    .font(.display(40, relativeTo: .largeTitle))
                    .tracking(-40 * 0.02)
                    .foregroundStyle(NirColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Group {
                    if codeStep { Text(L.t("login.code.sent_to", identifier)) } else { Text(signUp ? "signup.sub" : "login.welcome_sub") }
                }
                .font(.ui(16, relativeTo: .body))
                .foregroundStyle(NirColor.dim2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            AuthMascot(mood: mood, size: 34)
                .animation(nil, value: mood)
        }
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let n = session.notice { Notice(verbatim: n, severity: .info) }
            if codeStep { codeForm } else { identifierForm }
        }
    }

    private var identifierForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            Field(label: "login.identifier", text: $identifier, prompt: "login.identifier.prompt", mono: false, keyboard: .emailAddress, error: errorKey, id: "identifier")
                .submitLabel(.continue)
                .onSubmit { if valid { Task { await send() } } }
                .onChange(of: identifier) { errorKey = nil; error = nil }
            if let error { Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.circle.fill") }.font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.ink) }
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
                CodeField(code: $code, sent: sent, shake: shakes) { value in Task { await verify(value) } }
                if let error { Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.circle.fill") }.font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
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
                    .buttonStyle(.kitQuiet).disabled(busy).accessibilityIdentifier("resend")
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
        busy = true; error = nil; defer { busy = false }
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
    var shake = 0
    let onComplete: (String) -> Void
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) { ForEach(0..<6, id: \.self) { box($0) } }
                .keyframeAnimator(initialValue: CGFloat(0), trigger: shake) { content, x in content.offset(x: x) } keyframes: { _ in
                    let a: CGFloat = reduceMotion ? 0 : 1
                    LinearKeyframe(-9 * a, duration: 0.06); LinearKeyframe(8 * a, duration: 0.08)
                    LinearKeyframe(-5 * a, duration: 0.07); LinearKeyframe(0, duration: 0.08)
                }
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
