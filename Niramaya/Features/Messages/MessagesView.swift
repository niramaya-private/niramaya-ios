import SwiftUI

/// Words and icons for the three kinds the API sends. Anything else is shown as a plain message.
extension DoctorMessage {
    var kindKey: LocalizedStringKey {
        switch kind { case "reminder": "messages.kind.reminder"; case "followup": "messages.kind.followup"; case "note": "messages.kind.note"; default: "messages.kind.other" }
    }
    var kindIcon: String {
        switch kind { case "reminder": "bell"; case "followup": "stethoscope"; default: "note.text" }
    }
    var whenText: String {
        let d = when
        if Date().timeIntervalSince(d) < 7 * 86400 { return Fmt.ago(d) }
        // A date from an earlier year carries its year, so two messages a year apart never look alike.
        return Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? Fmt.dayMonth(d) : d.formatted(.dateTime.day().month(.abbreviated).year().locale(L.locale))
    }
    var kindWord: String {
        switch kind { case "reminder": L.t("messages.kind.reminder"); case "followup": L.t("messages.kind.followup"); case "note": L.t("messages.kind.note"); default: L.t("messages.kind.other") }
    }
    /// "Reminder, Dr. Om Rajpal, 10 min ago" on one line that wraps as a whole.
    var metaLine: String { ([kindWord, sender, whenText].compactMap { $0 }).joined(separator: " \u{00B7} ") }
    var previewText: String {
        let flat = (Self.plain(body) ?? "").split(whereSeparator: \.isNewline).joined(separator: " ")
        return String(flat.prefix(240))
    }
}

/// Messages: human conversations only, one row per person, the one you spoke with last on top. Doctor updates, reminders and results are
/// system items and live in the Notifications sheet behind the bell on Today. Unread is a bold name and an accent dot. Plain text only.
struct MessagesView: View {
    @Environment(AppState.self) private var app
    @Environment(ThreadsStore.self) private var threads
    @Environment(RealtimeClient.self) private var realtime
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var openThread: ConversationSummary?

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("messages.title", subtitle: "messages.sub", icon: "bubble.left.and.bubble.right", chips: threads.unreadTotal > 0 ? [PageChip(text: L.t("messages.unread_count", threads.unreadTotal), icon: "circle.fill", tone: .accent)] : [])
            if threads.failed && threads.threads.isEmpty {
                Notice(verbatim: L.t("messages.load_failed"), severity: .info) { Task { await threads.load() } }
            } else if !threads.loaded {
                SkeletonList(rows: 3)
            } else if threads.threads.isEmpty {
                NirGroup { EmptyState("messages.empty").padding(.vertical, 8) }
            } else {
                VStack(spacing: 10) {
                    ForEach(threads.threads) { t in row(t) }
                }
                .animation(reduce ? nil : .spring(duration: 0.45, bounce: 0.1), value: threads.threads.map(\.threadId))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $openThread) { t in ThreadView(threadId: t.threadId, name: t.counterpart.name) }
        .task {
            if !app.offline { await threads.load() }
            #if DEBUG
            if Launch.open == "thread", !threads.threads.isEmpty { openThread = threads.threads.first }
            #endif
        }
        .task {
            for await e in realtime.events() {
                switch e {
                case .messageNew(let m): threads.apply(m)
                case .messageRead, .resync: await threads.load()
                default: break
                }
            }
        }
        .refreshable { await threads.load() }
    }

    private func row(_ t: ConversationSummary) -> some View {
        Button { Haptic.selection(); openThread = t } label: {
            HStack(spacing: 14) {
                Text(verbatim: String((t.counterpart.name ?? "?").replacingOccurrences(of: "Dr. ", with: "").prefix(1)))
                    .font(.ui(18, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.accent)
                    .frame(width: 46, height: 46).background(NirColor.mintSoft, in: Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: t.counterpart.name ?? "\u{2013}").font(.ui(16, t.unread > 0 ? .uiStrong : .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).lineLimit(1)
                        Spacer(minLength: 4)
                        if let d = t.lastMessage?.createdAt { Text(verbatim: Fmt.ago(d)).font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.dim2).lineLimit(1) }
                    }
                    HStack(spacing: 8) {
                        Text(verbatim: t.lastMessage.flatMap { plainText($0.body) } ?? L.t("thread.none_yet")).font(.ui(14, relativeTo: .subheadline))
                            .foregroundStyle(t.unread > 0 ? NirColor.ink : NirColor.dim2).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if t.unread > 0 { Circle().fill(NirColor.accent).frame(width: 10, height: 10).accessibilityHidden(true) }
                    }
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 72)
            .nirLayered()
            .contentShape(Rectangle())
        }
        .buttonStyle(.kitPress)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: (t.unread > 0 ? L.t("messages.a11y.unread") + ". " : "") + (t.counterpart.name ?? "") + ". " + (t.lastMessage.flatMap { plainText($0.body) } ?? L.t("thread.none_yet"))))
    }
}
