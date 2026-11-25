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
            Color.paper.ignoresSafeArea()
            if sent { sentView } else { form }
        }
        .onAppear { Haptic.selection() }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Chip(text: Text(verbatim: langName), icon: "globe", fg: .muted)
                    Spacer()
                    Button { Haptic.selection(); showEnglish.toggle() } label: { Text(verbatim: "English") }.buttonStyle(.quiet).accessibilityAddTraits(showEnglish ? .isSelected : [])
                    Button { dismiss() } label: { Image(systemName: "xmark").frame(width: Space.target, height: Space.target) }.accessibilityLabel(Text("common.close")).foregroundStyle(Color.ink)
                }
                HStack(spacing: Space.m) {
                    NirmayaView(state: .concerned, size: 56)
                    SeverityChip(severity: .check)
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(L.t("safety.plan", procedure)).font(.display(28, relativeTo: .title)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text("safety.confirm_things").font(.bodyUI).foregroundStyle(Color.ink)
                    if showEnglish { Text(verbatim: L.t("safety.confirm_things", lang: "en")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
                }
                if let error { Notice(verbatim: error, severity: .check) }
                Card(padding: 0) {
                    ForEach(Array(flags.enumerated()), id: \.element.id) { i, f in
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text(verbatim: f.questionLocal ?? f.question).font(.ui(17, .medium)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                            if f.questionLocal != nil && showEnglish { Text(verbatim: f.question).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
                            if f.questionLocal == nil && f.language != "en" { Text("safety.no_translation").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
                            answerRow(f)
                        }
                        .padding(Space.l)
                        if i < flags.count - 1 { Divider().overlay(Color.line) }
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("safety.footer").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                    if showEnglish { Text(verbatim: L.t("safety.footer", lang: "en")).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
                    if machineTranslated || lang != "en" { StateChip(.draft, "safety.machine_chip") }
                }
                Button { Task { await send() } } label: { Text("safety.send") }.buttonStyle(.primary).disabled(!allAnswered || sending).accessibilityIdentifier("send-answers")
            }
            .padding(.horizontal, Space.margin).padding(.vertical, Space.l)
        }
    }

    private func answerRow(_ f: PatientFlag) -> some View {
        AdaptiveStack(spacing: Space.s) {
            ForEach([("yes", "safety.yes"), ("no", "safety.no"), ("not_sure", "safety.not_sure")], id: \.0) { (v, key) in
                let on = answers[f.id] == v
                Button { Haptic.selection(); answers[f.id] = v } label: {
                    HStack(spacing: 6) {
                        if on { Circle().fill(Color.accent).frame(width: 8, height: 8) }
                        Text(LocalizedStringKey(key)).font(.ui(17, .semibold)).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(on ? Color.accentText : Color.ink).frame(maxWidth: .infinity, minHeight: Space.rowMin).padding(.horizontal, 4)
                    .background(on ? Color.neem50 : Color.surface, in: RoundedRectangle(cornerRadius: Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(on ? Color.accent : Color.line, lineWidth: on ? 2 : 1))
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private var sentView: some View {
        VStack(spacing: Space.l) {
            NirmayaView(state: .done, size: 140)
            Text("safety.sent").font(.display(28, relativeTo: .title)).foregroundStyle(Color.ink).multilineTextAlignment(.center)
            Text("safety.sent.note").font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            Button { dismiss() } label: { Text("common.done") }.buttonStyle(.primary)
        }.padding(Space.margin)
    }

    private func send() async {
        sending = true; error = nil; defer { sending = false }
        do {
            for f in flags { if let a = answers[f.id] { let _: FlagAnswer = try await APIClient.shared.post("/api/patients/me/flags/\(f.id)", ["answer": a]) } }
            Haptic.success()
            await app.loadFlags()
            withAnimation(Motion.settle) { sent = true }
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
            Color.stopBg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(spacing: Space.m) { NirmayaView(state: .concerned, size: 64); SeverityChip(severity: .stop) }
                    Text("emergency.title").font(.display(32, relativeTo: .largeTitle)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    if !info.said.isEmpty { Text(L.t("emergency.you_wrote", info.said)).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true) }
                    Button { openURL(URL(string: "tel:112")!) } label: { Label { Text("emergency.call_112").font(.ui(22, .semibold)) } icon: { Image(systemName: "phone.fill") } }
                        .buttonStyle(PrimaryButtonStyle(tint: .stop)).frame(minHeight: 72).accessibilityIdentifier("call-112")
                    Button { openURL(URL(string: "tel:108")!) } label: { Label("emergency.call_108", systemImage: "cross.case.fill") }.buttonStyle(SecondaryButtonStyle(tint: .stop))
                    Card(title: "emergency.while_wait") {
                        Text("emergency.wait.1").font(.bodyUI).foregroundStyle(Color.ink)
                        Text("emergency.wait.2").font(.bodyUI).foregroundStyle(Color.ink)
                        Text("emergency.wait.3").font(.bodyUI).foregroundStyle(Color.ink)
                    }
                    Text("emergency.tele_manas").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.ink)
                    Button { dismiss() } label: { Text("emergency.safe_back") }.buttonStyle(.quiet).frame(maxWidth: .infinity)
                    Text("emergency.disclaimer").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .center)
                }.padding(Space.margin)
            }
        }
        .onAppear { Haptic.warning() }
    }
}
