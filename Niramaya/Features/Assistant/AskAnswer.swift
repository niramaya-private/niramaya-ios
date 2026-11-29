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

    var body: some View { content.nirEntrance(0) }

    private var content: some View {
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
            AskBot(phase: vm.phase) {
                Text(verbatim: turn.message ?? "").font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.ink).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .contextMenu { Button { UIPasteboard.general.string = turn.message } label: { Label("ask.copy", systemImage: "doc.on.doc") } }
            .accessibilityElement(children: .combine).accessibilityIdentifier("smalltalk")
        case .refusal: AskRefusalCard(turn: turn, onRephrase: onRephrase, onOpenRecords: onOpenRecords)
        case .error: AskErrorCard(turn: turn, offline: offline) { Task { await vm.retry(turn) } }
        default: AskAnswerCard(turn: turn, vm: vm, onSource: onSource)
        }
    }
}

/// Nirmaya's side of the chat: a small face and a layered card.
struct AskBot<Content: View>: View {
    var phase: AskPhase = .idle
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            NirmayaAvatar(size: 28, phase: .idle).padding(.top, 2)
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nirLayered(radius: 18)
        }
        .padding(.trailing, 20)
    }
}

/// The answer: steps while it works, the words appearing, a Confirmed or Draft chip, quiet source chips and the actions.
/// Hold the card to copy it.
struct AskAnswerCard: View {
    let turn: AskTurn
    let vm: AskVM
    var onSource: (AskCite, Int) -> Void
    @State private var english = false

    private var running: Bool { turn.outcome == .streaming }

    var body: some View {
        let order = turn.citeOrder
        AskBot(phase: running ? .thinking : .idle) {
            if running {
                ForEach(turn.steps) { AskStepChip(step: $0) }
                if turn.steps.isEmpty || turn.sentences.isEmpty { AskTyping() }
            }
            if !turn.sentences.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(shown(order: order).enumerated()), id: \.offset) { _, s in s }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: (english ? turn.englishSentences?.map(\.text) : nil)?.joined(separator: " ") ?? turn.plainText))
                HStack(spacing: 6) {
                    if turn.draft == true { StateChip(.draft, "ask.draft_chip") } else if !order.isEmpty { StateChip(.confirmed, "ask.confirmed_chip") }
                    if turn.hasEnglish { TagChip(text: Text("ask.translated"), icon: "character.bubble") }
                }
                if turn.revealed == nil, !order.isEmpty { AskCiteChips(order: order, cites: turn.cites, open: onSource) }
                if turn.revealed == nil {
                    HStack(spacing: 4) {
                        AskListenButton(playing: vm.speaking && vm.speakingTurn == turn.id, progress: vm.speakProgress) { vm.listen(turn) }
                        if turn.hasEnglish {
                            Button { Haptic.selection(); english.toggle() } label: { Text(english ? "ask.show_translated" : "ask.show_english") }
                                .buttonStyle(.kitQuiet).accessibilityIdentifier("show-english")
                        }
                        Spacer(minLength: 0)
                        Button { Haptic.selection(); UIPasteboard.general.string = turn.plainText } label: { Image(systemName: "doc.on.doc").frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.kitQuiet).accessibilityLabel(Text("ask.copy")).accessibilityIdentifier("copy-answer")
                    }
                    if let n = turn.notice { Notice(verbatim: n) }
                    #if DEBUG
                    if let tm = turn.timings { Text(verbatim: "server \(tm["total_ms"] ?? tm["totalMs"] ?? 0) ms, model calls \(tm["model_calls"] ?? tm["modelCalls"] ?? 0)").font(.ui(11)).foregroundStyle(NirColor.dim) }
                    #endif
                }
            }
        }
        .contextMenu {
            Button { UIPasteboard.general.string = turn.plainText } label: { Label("ask.copy", systemImage: "doc.on.doc") }
            if turn.hasEnglish { Button { english.toggle() } label: { Label(english ? "ask.show_translated" : "ask.show_english", systemImage: "character.bubble") } }
            Button { vm.listen(turn) } label: { Label("ask.listen", systemImage: "speaker.wave.2") }
        }
        .accessibilityIdentifier("answer")
    }

    /// The sentences as text, cut to the words revealed so far. A source number appears once its sentence is complete.
    private func shown(order: [String]) -> [Text] {
        let list = english ? (turn.englishSentences ?? turn.sentences) : turn.sentences
        var budget = turn.revealed ?? Int.max
        var out: [Text] = []
        for s in list {
            let words = s.text.split(separator: " ", omittingEmptySubsequences: false)
            if budget <= 0 { break }
            let take = min(words.count, budget); budget -= take
            let complete = take == words.count
            var t = Text(verbatim: words.prefix(take).joined(separator: " "))
            if complete { for c in s.cites { if let n = order.firstIndex(of: c).map({ $0 + 1 }), n <= 50 { t = Text("\(t) \(Text(Image(systemName: "\(n).circle.fill")).font(.system(size: 14)).foregroundColor(NirColor.accent))") } } }
            out.append(t.font(.ui(16, relativeTo: .body)).foregroundColor(NirColor.ink))
        }
        return out
    }
}

/// "I can't answer that from your records": a serious state, never an answer and never red. Says why, offers next steps.
struct AskRefusalCard: View {
    let turn: AskTurn
    var onRephrase: (String) -> Void
    var onOpenRecords: () -> Void

    private var advice: Bool { turn.code == "ADVICE_NOT_ALLOWED" || turn.code == "MEDICAL_ADVICE_NOT_ALLOWED" }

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
                if !turn.question.isEmpty { Button { retry() } label: { Label("common.retry", systemImage: "arrow.clockwise").frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.kitQuiet).disabled(offline).accessibilityIdentifier("ask-retry") }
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
