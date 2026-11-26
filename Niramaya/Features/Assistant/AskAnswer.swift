import SwiftUI

/// One turn: the question, then whatever Nirmaya answered. Every outcome has its own look, and an emergency never looks like an answer.
struct AskTurnView: View {
    let turn: AskTurn
    let live: Bool
    let orb: OrbState
    let vm: AskVM
    let offline: Bool
    var onSource: (AskCite, Int) -> Void
    var onRephrase: (String) -> Void
    var onOpenRecords: () -> Void
    @Environment(AppState.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !turn.question.isEmpty { AskUserBubble(turn: turn) }
            switch turn.outcome {
            case .emergency: AskEmergencyCard(turn: turn)
            default:
                HStack(alignment: .top, spacing: 8) {
                    AskAvatar(size: 28, live: live ? avatarState : nil).padding(.top, 2)
                    reply.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var avatarState: OrbState {
        if turn.outcome == .streaming { return .thinking }
        if vm.speakingTurn == turn.id { return .speaking }
        return turn.outcome == .error ? .error : .idle
    }

    @ViewBuilder private var reply: some View {
        switch turn.outcome {
        case .streaming: AskAnswerCard(turn: turn, vm: vm, onSource: onSource)
        case .smalltalk:
            AskCard { Text(verbatim: turn.message ?? "").font(.ui(16)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
                .accessibilityIdentifier("smalltalk")
        case .refusal: AskRefusalCard(turn: turn, onRephrase: onRephrase, onOpenRecords: onOpenRecords)
        case .error: AskErrorCard(turn: turn, offline: offline) { Task { await vm.retry(turn) } }
        default: AskAnswerCard(turn: turn, vm: vm, onSource: onSource)
        }
    }
}

/// The answer: steps, the text with numbered badges, a Sources row, and the actions.
struct AskAnswerCard: View {
    let turn: AskTurn
    let vm: AskVM
    var onSource: (AskCite, Int) -> Void
    @State private var english = false

    private var running: Bool { turn.outcome == .streaming }

    var body: some View {
        let order = turn.citeOrder
        AskCard {
            VStack(alignment: .leading, spacing: 12) {
                if !turn.steps.isEmpty || running { AskSteps(steps: turn.steps, running: running) }
                if !turn.sentences.isEmpty {
                    HStack(spacing: 6) {
                        StateChip(.draft, "ask.draft_chip")
                        if turn.hasEnglish { TagChip(text: Text("ask.translated"), icon: "character.bubble") }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(turn.sentences) { s in sentence(s, order: order) }
                    }
                }
                if turn.outcome == .answer {
                    if !order.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("assistant.sources").font(.ui(12, .uiMedium, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                            AskFlow(spacing: 8, lineSpacing: 0) {
                                ForEach(Array(order.enumerated()), id: \.offset) { i, id in
                                    if let c = turn.cites[id] { AskSourceChip(n: i + 1, cite: c) { onSource(c, i + 1) } }
                                }
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        AskListenButton(playing: vm.speaking && vm.speakingTurn == turn.id, progress: vm.speakProgress) { vm.listen(turn) }
                        if turn.hasEnglish {
                            Button { Haptic.selection(); english.toggle() } label: { Text(english ? "ask.show_translated" : "ask.show_english") }
                                .buttonStyle(.kitQuiet).accessibilityIdentifier("show-english")
                        }
                        Spacer(minLength: 0)
                    }
                    if turn.trimmed { Text("assistant.trimmed").font(.ui(12.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                    if let n = turn.notice { Notice(verbatim: n) }
                }
            }
        }
        .accessibilityIdentifier("answer")
    }

    private func sentence(_ s: AskSentence, order: [String]) -> some View {
        let shown = english ? (s.original ?? s.text) : s.text
        var t = Text(verbatim: shown)
        for c in s.cites {
            if let n = order.firstIndex(of: c).map({ $0 + 1 }), n <= 50 {
                let badge = Text(Image(systemName: "\(n).circle.fill")).font(.system(size: 13)).foregroundColor(NirColor.pine)
                t = Text("\(t) \(badge)")
            }
        }
        return t.font(.ui(16)).foregroundStyle(NirColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
}

/// "I can't answer that from your records": calm, with what to do next. Not red.
struct AskRefusalCard: View {
    let turn: AskTurn
    var onRephrase: (String) -> Void
    var onOpenRecords: () -> Void

    private var advice: Bool { turn.code == "ADVICE_NOT_ALLOWED" }

    var body: some View {
        AskCard(fill: NirColor.wash, stroke: NirColor.rule) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: advice ? "hand.raised.fill" : "tray").font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.pine)
                        .frame(width: 30, height: 30).background(NirColor.surface, in: Circle())
                    if advice { StateChip(.unknown, "ask.no_advice") }
                    else { Text("ask.refusal.cant").font(.display(18, relativeTo: .headline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
                }
                if let m = turn.message { Text(verbatim: m).font(.ui(15.5)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
                if !advice {
                    KitHairline()
                    Text("ask.try_instead").font(.ui(12, .uiMedium, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                    next("arrow.triangle.2.circlepath", "ask.try.rephrase") { onRephrase(turn.question) }
                    next("doc.badge.plus", "ask.try.add_doc", action: onOpenRecords)
                    next("stethoscope", "ask.try.doctor", action: nil)
                }
            }
        }
        .accessibilityIdentifier("refusal")
    }

    @ViewBuilder private func next(_ icon: String, _ key: LocalizedStringKey, action: (() -> Void)?) -> some View {
        let row = HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(NirColor.pine2).frame(width: 22)
            Text(key).font(.ui(15, .uiMedium)).foregroundStyle(NirColor.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if action != nil { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.dim) }
        }
        .frame(minHeight: 40)
        if let action { Button { Haptic.selection(); action() } label: { row.contentShape(Rectangle()) }.buttonStyle(.kitPress) } else { row }
    }
}

/// Something went wrong, in plain words, with a way to try again.
struct AskErrorCard: View {
    let turn: AskTurn
    let offline: Bool
    let retry: () -> Void
    var body: some View {
        AskCard {
            VStack(alignment: .leading, spacing: 10) {
                SeverityChip(severity: .notChecked, text: "ask.error.chip")
                Text(verbatim: turn.message ?? L.t("error.generic")).font(.ui(15.5)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                if !turn.question.isEmpty { Button { retry() } label: { Label("common.retry", systemImage: "arrow.clockwise") }.buttonStyle(.kitQuiet).disabled(offline).accessibilityIdentifier("ask-retry") }
            }
        }
        .accessibilityIdentifier("ask-error")
    }
}

/// The emergency card is full width on a rose ground with a large call button. It never has the mascot, a Draft chip or sources.
struct AskEmergencyCard: View {
    let turn: AskTurn
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.octagon.fill").font(.system(size: 22)).foregroundStyle(NirColor.alert)
                Text("emergency.title").font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: turn.message ?? L.t("emergency.disclaimer")).font(.ui(15.5)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
            Button { Haptic.rigid(); openURL(URL(string: "tel:112")!) } label: {
                Label { Text("emergency.call_112").font(.ui(20, .uiStrong)) } icon: { Image(systemName: "phone.fill") }
                    .foregroundStyle(NirColor.background).frame(maxWidth: .infinity, minHeight: 60).background(NirColor.alert, in: Capsule())
            }
            .buttonStyle(.kitPress).accessibilityIdentifier("ask-call-112")
            VStack(alignment: .leading, spacing: 8) {
                Text("emergency.while_wait").font(.ui(12, .uiStrong, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                ForEach(1...3, id: \.self) { n in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: "\(n)").font(.figure(12)).foregroundStyle(NirColor.background).frame(width: 20, height: 20).background(NirColor.ink, in: Circle())
                        Text(verbatim: L.t("emergency.wait.\(n)")).font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(KitLayout.panelPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NirColor.rose, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.alert, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("emergency")
    }
}

/// The sheet a numbered source opens: the exact supporting text, where it is from, and a way to open it in the app.
struct AskSourceSheet: View {
    let cite: AskCite
    let n: Int
    var open: ((Int) -> Void)?

    var body: some View {
        let k = AskFmt.kind(cite.sourceType)
        NirSheet(title: "source.title") {
            HStack(spacing: 8) {
                CiteBadge(n: n, size: 24)
                TagChip(text: Text(verbatim: k.label), icon: k.icon)
            }
            Text(verbatim: cite.text).font(.ui(16)).foregroundStyle(NirColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .padding(KitLayout.panelPadding).frame(maxWidth: .infinity, alignment: .leading)
                .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.sm, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.sm, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
                .accessibilityIdentifier("source-text")
            StateChip(.confirmed, "source.from_record")
            if let tab = AskView.tab(for: cite.sourceType), let open {
                Button { open(tab) } label: { Label("source.open", systemImage: "arrow.right").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("source-open")
            }
        }
        .presentationDetents([.height(440), .large])
    }
}
