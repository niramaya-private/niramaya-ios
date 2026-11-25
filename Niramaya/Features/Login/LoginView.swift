import SwiftUI

/// Phone or email, then a six digit code. Language picker at the top. No password.
struct LoginFlow: View {
    @Environment(Session.self) private var session
    @AppStorage("lang") private var lang = "en"
    @State private var identifier = ""
    @State private var step = Launch.open == "logincode" ? 1 : 0
    @State private var sent: OtpSent?
    @State private var busy = false
    @State private var error: String?
    @State private var errorKey: LocalizedStringKey?

    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()
            if step == 0 { LoginIdentifierView(identifier: $identifier, busy: busy, error: error, errorKey: errorKey, submit: { Task { await send() } }) }
            else { LoginCodeView(identifier: identifier, sent: sent, back: { withAnimation(Motion.settle) { step = 0 } }, resend: { Task { await send(stay: true) } }) }
        }
        .task {
            if Launch.open == "logincode" { identifier = "meera.nair@niramaya.demo"; sent = OtpSent(sent: true, expiresIn: 300, resendAfter: 24, devCode: nil); return }
            if let id = Launch.value("-autologin") {
                identifier = id; await send()
                if Launch.has("-stopatcode") { return }
                if let c = sent?.devCode { try? await session.verify(identifier: id, code: c) }
            }
        }
    }

    private func send(stay: Bool = false) async {
        busy = true; error = nil; errorKey = nil; session.notice = nil
        defer { busy = false }
        do {
            sent = try await session.requestOtp(identifier.trimmingCharacters(in: .whitespaces))
            Haptic.light()
            if !stay { withAnimation(Motion.settle) { step = 1 } }
        } catch let e as APIError {
            Haptic.warning()
            if e.code == "NETWORK_ERROR" || e.code == "SERVER_UNREACHABLE" { errorKey = "login.error.offline" }
            else if e.status == 429 || e.code.contains("RATE") || e.code == "OTP_TOO_SOON" { errorKey = "login.error.rate" }
            else if e.code == "VALIDATION_ERROR" || e.code == "INVALID_IDENTIFIER" { errorKey = "login.error.invalid" }
            else { error = e.errorDescription }
        } catch { self.error = error.localizedDescription }
    }
}

struct LoginIdentifierView: View {
    @Binding var identifier: String
    var busy: Bool
    var error: String?
    var errorKey: LocalizedStringKey?
    var submit: () -> Void
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("lang") private var lang = "en"
    @State private var arrived = false
    @FocusState private var focused: Bool

    private var valid: Bool { identifier.trimmingCharacters(in: .whitespaces).count >= 3 }
    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Space.l) {
                    HStack {
                        Spacer()
                        Menu {
                            ForEach(Config.languages, id: \.code) { l in Button(l.name) { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } }
                        } label: { Label { Text(verbatim: langName) } icon: { Image(systemName: "globe") }.font(.ui(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.ink).padding(.horizontal, Space.m).frame(minHeight: Space.target).background(Color.wash, in: Capsule()) }
                            .accessibilityLabel(Text("login.language"))
                    }
                    NirmayaView(state: .idle, size: 132).scaleEffect(arrived || reduce ? 1 : 0.7).opacity(arrived || reduce ? 1 : 0).padding(.top, Space.m)
                    VStack(spacing: Space.xs) {
                        Text("login.welcome").font(.display(36, relativeTo: .largeTitle)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                        Text("login.enter").font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    }
                    if let n = session.notice { Notice(verbatim: n, severity: .check) }
                    VStack(alignment: .leading, spacing: Space.s) {
                        Field(label: "login.identifier", text: $identifier, prompt: "login.identifier.prompt", mono: true, keyboard: .emailAddress, error: errorKey, id: "identifier")
                            .focused($focused).submitLabel(.continue).onSubmit { if valid { submit() } }
                        if let error { Notice(verbatim: error, severity: .check) }
                        Text("login.hint").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
                    }
                    Button { submit() } label: { if busy { ProgressView().tint(.white) } else { Text("login.continue") } }
                        .buttonStyle(.primary).disabled(!valid || busy).accessibilityIdentifier("send")
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: Space.s) {
                        ForEach(Config.languages.prefix(5), id: \.code) { l in
                            Button { Haptic.selection(); lang = l.code } label: {
                                Text(verbatim: l.name).font(.ui(15, .medium, relativeTo: .subheadline)).lineLimit(1).fixedSize().foregroundStyle(lang == l.code ? Color.accentText : Color.muted)
                                    .padding(.horizontal, Space.m).frame(minHeight: Space.target)
                                    .background(lang == l.code ? Color.neem50 : Color.clear, in: Capsule()).overlay(Capsule().strokeBorder(lang == l.code ? Color.accent : Color.line))
                            }.buttonStyle(.plain).accessibilityAddTraits(lang == l.code ? .isSelected : [])
                        }
                    }.padding(.horizontal, 2) }
                }
                .padding(.horizontal, Space.margin).padding(.top, Space.s)
            }
            .scrollDismissesKeyboard(.interactively)
            DisclaimerBar().padding(.bottom, Space.s)
        }
        .onAppear { withAnimation(Motion.spring.delay(0.1)) { arrived = true } }
    }
}

struct LoginCodeView: View {
    let identifier: String
    let sent: OtpSent?
    var back: () -> Void
    var resend: () -> Void
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var code = ""
    @State private var wrong = false
    @State private var shake: CGFloat = 0
    @State private var busy = false
    @State private var left = 0
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Space.l) {
                    HStack { Button { back() } label: { Label("common.back", systemImage: "chevron.left") }.buttonStyle(.quiet); Spacer() }
                    NirmayaView(state: .idle, size: 84)
                    VStack(spacing: Space.xs) {
                        Text("login.code.title").font(.display(32, relativeTo: .largeTitle)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                        Text(L.t("login.code.sent_to", identifier)).font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    }
                    ZStack {
                        TextField("", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode).focused($focused).opacity(0.01).frame(width: 1, height: 1)
                            .onChange(of: code) { _, v in
                                let digits = String(v.filter(\.isNumber).prefix(6))
                                if digits != v { code = digits }
                                wrong = false; error = nil
                                if digits.count == 6 && sent?.devCode != digits { Task { await verify() } }
                            }
                            .accessibilityIdentifier("code")
                        HStack(spacing: Space.s) {
                            ForEach(0..<6, id: \.self) { i in
                                let ch = i < code.count ? String(Array(code)[i]) : ""
                                Text(verbatim: ch).font(.data(26, .medium, relativeTo: .title)).foregroundStyle(Color.ink)
                                    .frame(maxWidth: 60, minHeight: 60)
                                    .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.input))
                                    .overlay(RoundedRectangle(cornerRadius: Radius.input).strokeBorder(wrong ? Color.stop : (i == code.count && focused ? Color.accent : Color.line), lineWidth: wrong || (i == code.count && focused) ? 2 : 1))
                            }
                        }
                        .offset(x: shake).onTapGesture { focused = true }.accessibilityHidden(true)
                    }
                    if wrong { Label { Text("login.code.wrong") } icon: { Image(systemName: "exclamationmark.triangle.fill") }.font(.ui(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.stop) }
                    if let error { Notice(verbatim: error, severity: .check) }
                    if sent?.devCode != nil { Text("login.demo_hint").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted).multilineTextAlignment(.center) }
                    if left > 0 { Text(L.t("login.code.resend_in", left / 60, left % 60)).font(.data(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
                    else { Button { resend(); left = sent?.resendAfter ?? 30 } label: { Text("login.code.resend") }.buttonStyle(.quiet) }
                    Button { Task { await verify() } } label: { if busy { ProgressView().tint(.white) } else { Text("login.verify") } }
                        .buttonStyle(.primary).disabled(code.count != 6 || busy).accessibilityIdentifier("verify")
                }
                .padding(.horizontal, Space.margin).padding(.top, Space.s)
            }
            .scrollDismissesKeyboard(.interactively)
            DisclaimerBar().padding(.bottom, Space.s)
        }
        .task {
            left = sent?.resendAfter ?? 30
            if let dev = sent?.devCode { code = dev } else { focused = true }
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if left > 0 { left -= 1 } }
        }
    }

    private func verify() async {
        guard code.count == 6, !busy else { return }
        busy = true; defer { busy = false }
        do { try await session.verify(identifier: identifier, code: code) }
        catch let e as APIError {
            if e.code == "NOT_PATIENT" { back(); return }
            Haptic.warning(); wrong = true
            if e.code == "NETWORK_ERROR" { wrong = false; error = L.t("login.error.offline") } else if e.code == "OTP_LOCKED" || e.code == "OTP_EXPIRED" { error = e.errorDescription }
            if !reduce { withAnimation(.linear(duration: 0.05).repeatCount(4, autoreverses: true)) { shake = 3 }; try? await Task.sleep(for: .milliseconds(220)); shake = 0 }
            code = ""
        } catch {}
    }
}
