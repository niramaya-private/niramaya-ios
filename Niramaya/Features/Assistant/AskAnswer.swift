import SwiftUI

/// One turn: the question, then whatever Nirmaya answered. Every outcome has its own look, and an emergency never looks like an answer.
struct AskTurnView: View {
    let turn: AskTurn
    let live: Bool
    let vm: AskVM
    let offline: Bool
    var onSource: (AskCite, Int) -> Void
    var onRephrase: (String) -> Void
    var onOpenRecords: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !turn.question.isEmpty { AskUserBubble(turn: turn) }
            switch turn.outcome {
            case .emergency: AskEmergencyCard(turn: turn)
            default: reply.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var reply: some View {
        switch turn.outcome {
        case .smalltalk:
            VStack(alignment: .leading, spacing: 6) {
                AskAssistantLabel()
                Text(verbatim: turn.message ?? "").font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("smalltalk")
        case .refusal: AskRefusalCard(turn: turn, onRephrase: onRephrase, onOpenRecords: onOpenRecords)
        case .error: AskErrorCard(turn: turn, offline: offline) { Task { await vm.retry(turn) } }
        default: AskAnswerCard(turn: turn, vm: vm, onSource: onSource)
        }
    }
}

/// The answer as readable text: label, steps, a Draft chip, the sentences with numbered badges, a Sources group, the actions.
struct AskAnswerCard: View {
    let turn: AskTurn
    let vm: AskVM
    var onSource: (AskCite, Int) -> Void
    @State private var english = false

    private var running: Bool { turn.outcome == .streaming }

    var body: some View {
        let order = turn.citeOrder
        VStack(alignment: .leading, spacing: 10) {
            AskAssistantLabel()
            if !turn.steps.isEmpty || running { AskSteps(steps: turn.steps, running: running) }
            if !turn.sentences.isEmpty {
                HStack(spacing: 6) {
                    StateChip(.draft, "ask.draft_chip")
                    if turn.hasEnglish { TagChip(text: Text("ask.translated"), icon: "character.bubble") }
                }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(turn.sentences) { s in sentence(s, order: order) }
                }
            }
            if turn.outcome == .answer {
                if !order.isEmpty {
                    NirGroup(header: "assistant.sources") {
                        ForEach(Array(order.enumerated()), id: \.offset) { i, id in
                            if let c = turn.cites[id] { AskSourceRow(n: i + 1, cite: c) { onSource(c, i + 1) } }
                        }
                    }
                    .padding(.top, 4)
                }
                HStack(spacing: 8) {
                    AskListenButton(playing: vm.speaking && vm.speakingTurn == turn.id, progress: vm.speakProgress) { vm.listen(turn) }
                    if turn.hasEnglish {
                        Button { Haptic.selection(); english.toggle() } label: { Text(english ? "ask.show_translated" : "ask.show_english") }
                            .buttonStyle(.kitQuiet).accessibilityIdentifier("show-english")
                    }
                    Spacer(minLength: 0)
                }
                if turn.trimmed { Text("assistant.trimmed").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                if let n = turn.notice { Notice(verbatim: n) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("answer")
    }

    private func sentence(_ s: AskSentence, order: [String]) -> some View {
        let shown = english ? (s.original ?? s.text) : s.text
        var t = Text(verbatim: shown)
        var nums: [Int] = []
        for c in s.cites {
            if let n = order.firstIndex(of: c).map({ $0 + 1 }), n <= 50 {
                nums.append(n)
                let badge = Text(Image(systemName: "\(n).circle.fill")).font(.system(size: 14)).foregroundColor(NirColor.accent)
                t = Text("\(t) \(badge)")
            }
        }
        let spoken = shown + (nums.isEmpty ? "" : ". " + nums.map { L.t("source.label") + " \($0)" }.joined(separator: ", "))
        return t.font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(Text(verbatim: spoken))
    }
}

/// "I can't answer that from your records": a serious state, never an answer and never red. Says why, offers next steps.
struct AskRefusalCard: View {
    let turn: AskTurn
    var onRephrase: (String) -> Void
    var onOpenRecords: () -> Void

    private var advice: Bool { turn.code == "ADVICE_NOT_ALLOWED" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AskAssistantLabel()
            AskPanel(stroke: NirColor.ink) {
                VStack(alignment: .leading, spacing: 12) {
                    StateChip(.unknown, advice ? "ask.no_advice" : "ask.no_source")
                    if !advice {
                        Text("ask.refusal.cant").font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    }
                    if let m = turn.message, !m.isEmpty { Text(verbatim: m).font(.ui(15.5, relativeTo: .body)).foregroundStyle(NirColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
                    VStack(spacing: 0) {
                        if !advice {
                            KitHairline()
                            next("arrow.triangle.2.circlepath", "ask.try.rephrase") { onRephrase(turn.question) }
                            KitHairline()
                            next("doc.badge.plus", "ask.try.add_doc", action: onOpenRecords)
                        }
                        KitHairline()
                        next("stethoscope", "ask.try.doctor", action: nil)
                    }
                }
            }
        }
        .accessibilityIdentifier("refusal")
    }

    @ViewBuilder private func next(_ icon: String, _ key: LocalizedStringKey, action: (() -> Void)?) -> some View {
        let row = HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 14, weight: .regular)).foregroundStyle(NirColor.dim2).frame(width: 22).accessibilityHidden(true)
            Text(key).font(.ui(15, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if action != nil { Chevron() }
        }
        .padding(.vertical, 6).frame(minHeight: 44)
        if let action { Button { Haptic.selection(); action() } label: { row.contentShape(Rectangle()) }.buttonStyle(.plain) } else { row }
    }
}

/// Something went wrong, in plain words, with a way to try again.
struct AskErrorCard: View {
    let turn: AskTurn
    let offline: Bool
    let retry: () -> Void
    var body: some View {
        AskPanel {
            VStack(alignment: .leading, spacing: 10) {
                SeverityChip(severity: .notChecked, text: "ask.error.chip")
                Text(verbatim: turn.message ?? L.t("error.generic")).font(.ui(15.5, relativeTo: .body)).foregroundStyle(NirColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                if !turn.question.isEmpty { Button { retry() } label: { Label("common.retry", systemImage: "arrow.clockwise") }.buttonStyle(.kitQuiet).disabled(offline).accessibilityIdentifier("ask-retry") }
            }
        }
        .accessibilityIdentifier("ask-error")
    }
}

/// The emergency card is full width on a rose ground with a large call button. It never has a Draft chip or sources.
struct AskEmergencyCard: View {
    let turn: AskTurn
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "exclamationmark.octagon.fill").font(.system(size: 20)).foregroundStyle(NirColor.alert).accessibilityHidden(true)
                Text("emergency.title").font(.ui(21, .uiStrong, relativeTo: .title3)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(verbatim: turn.message ?? L.t("emergency.disclaimer")).font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            Button { Haptic.rigid(); openURL(URL(string: "tel:112")!) } label: {
                Label { Text("emergency.call_112").font(.ui(19, .uiStrong, relativeTo: .title3)) } icon: { Image(systemName: "phone.fill") }
                    .foregroundStyle(NirColor.onAccent).frame(maxWidth: .infinity, minHeight: 56).background(NirColor.alert, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
            }
            .buttonStyle(.kitPress).accessibilityIdentifier("ask-call-112")
            VStack(alignment: .leading, spacing: 8) {
                Text("emergency.while_wait").font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                ForEach(1...3, id: \.self) { n in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: "\(n)").font(.figure(12)).foregroundStyle(NirColor.onAccent).frame(width: 20, height: 20).background(NirColor.ink, in: Circle())
                        Text(verbatim: L.t("emergency.wait.\(n)")).font(.ui(15, relativeTo: .body)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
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
                StateChip(.confirmed, "source.from_record")
            }
            .accessibilityElement(children: .combine)
            Text(verbatim: cite.text).font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .padding(KitLayout.panelPadding).frame(maxWidth: .infinity, alignment: .leading)
                .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
                .accessibilityIdentifier("source-text")
            if let tab = AskView.tab(for: cite.sourceType), let open {
                Button { open(tab) } label: { Label("source.open", systemImage: "arrow.right").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("source-open")
            }
        }
        .presentationDetents([.height(420), .large])
    }
}
