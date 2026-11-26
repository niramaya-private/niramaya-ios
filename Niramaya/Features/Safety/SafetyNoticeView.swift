import SwiftUI

/// Patient side of the pre-procedure check. It asks, it never says safe. The API decides what is asked.
struct SafetyNoticeView: View {
    @Environment(AppState.self) private var app
    @Environment(Session.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lang") private var lang = "en"
    @State private var answers: [String: String] = [:]
    @State private var showEnglish = Launch.has("-english")
    @State private var sending = false
    @State private var error: String?
    @State private var sent = false

    private var flags: [PatientFlag] { app.flags }
    private var procedure: String { flags.first?.procedure ?? "" }
    private var machineTranslated: Bool { flags.contains { $0.questionLocal != nil } }
    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }
    private var allAnswered: Bool { !flags.isEmpty && flags.allSatisfy { answers[$0.id] != nil } }

    var body: some View {
        ZStack {
            NirColor.background.ignoresSafeArea()
            if sent { sentView } else { form }
        }
        .onAppear { Haptic.selection() }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    TagChip(text: Text(verbatim: langName), icon: "globe")
                    Spacer()
                    if lang != "en" { Button { Haptic.selection(); showEnglish.toggle() } label: { Text(verbatim: "English") }.buttonStyle(.kitQuiet).accessibilityAddTraits(showEnglish ? .isSelected : []) }
                    Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel(Text("common.close")).foregroundStyle(NirColor.ink)
                }
                HStack(spacing: 12) {
                    MascotBadge(size: 36, needsYou: true)
                    SeverityChip(severity: .check)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t("safety.plan", procedure)).font(.display(28, relativeTo: .title)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text("safety.confirm_things").font(.ui(15)).foregroundStyle(NirColor.ink)
                    if showEnglish { Text(verbatim: L.t("safety.confirm_things", lang: "en")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                }
                if let error { Notice(verbatim: error, severity: .info) }
                Card(padding: 0) {
                    ForEach(Array(flags.enumerated()), id: \.element.id) { i, f in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: f.questionLocal ?? f.question).font(.ui(17, .uiMedium)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                            if f.questionLocal != nil && showEnglish { Text(verbatim: f.question).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                            if f.questionLocal == nil && f.language != "en" { Text("safety.no_translation").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                            answerRow(f)
                        }
                        .padding(16)
                        if i < flags.count - 1 { KitHairline() }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("safety.footer").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                    if showEnglish { Text(verbatim: L.t("safety.footer", lang: "en")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                    if machineTranslated || lang != "en" { StateChip(.draft, "safety.machine_chip") }
                }
                Button { Task { await send() } } label: { Text("safety.send") }.buttonStyle(.kit(.primary, fullWidth: true)).disabled(!allAnswered || sending).accessibilityIdentifier("send-answers")
            }
            .padding(.horizontal, KitLayout.gutter).padding(.vertical, 16)
        }
    }

    private func answerRow(_ f: PatientFlag) -> some View {
        AdaptiveStack(spacing: 8) {
            ForEach([("yes", "safety.yes"), ("no", "safety.no"), ("not_sure", "safety.not_sure")], id: \.0) { (v, key) in
                let on = answers[f.id] == v
                Button { Haptic.selection(); answers[f.id] = v } label: {
                    Text(LocalizedStringKey(key)).font(.ui(15, .uiStrong)).multilineTextAlignment(.center)
                        .foregroundStyle(on ? NirColor.background : NirColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 48).padding(.horizontal, 4)
                        .background(on ? NirColor.ink : NirColor.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? NirColor.ink : NirColor.line, lineWidth: 1))
                        .contentShape(Capsule())
                }.buttonStyle(.kitPress).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var sentView: some View {
        VStack(spacing: 16) {
            MascotBadge(size: 110)
            Text("safety.sent").font(.display(28, relativeTo: .title)).foregroundStyle(NirColor.ink).multilineTextAlignment(.center)
            Text("safety.sent.note").font(.ui(15)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
            Button { dismiss() } label: { Text("common.done") }.buttonStyle(.kit(.primary, fullWidth: true))
        }.padding(KitLayout.gutter)
    }

    private func send() async {
        sending = true; error = nil; defer { sending = false }
        do {
            for f in flags { if let a = answers[f.id] { let _: FlagAnswer = try await APIClient.shared.post("/api/patients/me/flags/\(f.id)", ["answer": a]) } }
            Haptic.success()
            await app.loadFlags()
            withAnimation(NirMotion.standard()) { sent = true }
        } catch {
            await app.loadFlags()
            self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription
        }
    }
}

struct EmergencyView: View {
    let info: EmergencyInfo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            NirColor.surface.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) { MascotBadge(size: 40); SeverityChip(severity: .stop) }
                    Text("emergency.title").font(.display(32, relativeTo: .largeTitle)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if !info.said.isEmpty { Text(L.t("emergency.you_wrote", info.said)).font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
                    Button { openURL(URL(string: "tel:112")!) } label: { Label { Text("emergency.call_112").font(.ui(22, .uiStrong)) } icon: { Image(systemName: "phone.fill") } }
                        .buttonStyle(.plain).foregroundStyle(NirColor.background).padding(.horizontal, 20).frame(maxWidth: .infinity, minHeight: 72).background(NirColor.alert, in: Capsule()).accessibilityIdentifier("call-112")
                    Button { openURL(URL(string: "tel:108")!) } label: { Label("emergency.call_108", systemImage: "cross.case.fill") }.buttonStyle(.kit(.destructive, fullWidth: true))
                    Card(title: "emergency.while_wait") {
                        Text("emergency.wait.1").font(.ui(15)).foregroundStyle(NirColor.ink)
                        Text("emergency.wait.2").font(.ui(15)).foregroundStyle(NirColor.ink)
                        Text("emergency.wait.3").font(.ui(15)).foregroundStyle(NirColor.ink)
                    }
                    Text("emergency.tele_manas").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                    Button { dismiss() } label: { Text("emergency.safe_back") }.buttonStyle(.kitQuiet).frame(maxWidth: .infinity)
                    Text("emergency.disclaimer").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).frame(maxWidth: .infinity, alignment: .center)
                }.padding(KitLayout.gutter)
            }
        }
        .onAppear { Haptic.warning() }
    }
}
