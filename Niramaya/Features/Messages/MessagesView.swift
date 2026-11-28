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

/// The inbox: updates from the doctor, newest first, one grouped list. Unread is a bold title and an accent dot. Plain text only.
struct MessagesView: View {
    @Environment(MessagesStore.self) private var store
    @Environment(AppState.self) private var app
    @Environment(ThreadsStore.self) private var threads
    @State private var opened: DoctorMessage?
    @State private var openThread: ThreadSummary?
    @State private var didAutoOpen = false

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("messages.title", meta: store.unread + threads.unreadTotal > 0 ? L.t("messages.unread_count", store.unread + threads.unreadTotal) : nil)
            if store.stale { staleNote }
            doctorThreads
            if !store.loaded {
                SkeletonList(rows: 3)
            } else if store.items.isEmpty {
                // Never loaded and offline: say so (the note above), do not claim the inbox is empty.
                if !(store.stale && store.lastLoaded == nil) && threads.threads.isEmpty { NirGroup { EmptyState("messages.empty").padding(.vertical, 8) } }
            } else {
                list
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $opened) { m in MessageDetailView(id: m.id) }
        .navigationDestination(item: $openThread) { t in ThreadView(doctor: t.doctor) }
        .task {
            if !app.offline { await threads.load() }
            if !store.loaded { await store.load(offline: app.offline) }
            #if DEBUG
            if Launch.open == "messagedetail", !didAutoOpen {
                didAutoOpen = true
                let i = Int(Launch.value("-msgindex") ?? "0") ?? 0
                if store.items.indices.contains(i) { opened = store.items[i] }
            }
            #endif
        }
        .refreshable { await store.load(offline: app.offline); await threads.load() }
    }

    /// One row per treating doctor: the last words, an accent dot when something is unread.
    @ViewBuilder private var doctorThreads: some View {
        if !threads.threads.isEmpty {
            NirGroup(header: "thread.doctors") {
                ForEach(threads.threads) { t in
                    Button { Haptic.selection(); openThread = t } label: {
                        ListRow(title: Text(verbatim: t.doctor.name ?? "\u{2013}"),
                                subtitle: Text(verbatim: t.lastMessage.flatMap { plainText($0.body) } ?? L.t("thread.none_yet")),
                                unread: t.unread > 0,
                                leading: { IconDisc(symbol: "bubble.left") },
                                trailing: { if t.unread > 0 { Text(verbatim: "\(t.unread)").font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.ink) }; Chevron() })
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: (t.doctor.name ?? "") + (t.unread > 0 ? ". " + L.plural("thread.unread", t.unread) : "")))
                    .accessibilityHint(Text(verbatim: t.lastMessage.flatMap { plainText($0.body) } ?? ""))
                }
            }
        }
    }

    @ViewBuilder private var staleNote: some View {
        Notice(verbatim: store.lastLoaded.map { L.t("messages.offline_saved", Fmt.time($0)) } ?? L.t("messages.offline_none"))
    }

    private var list: some View {
        let fresh = store.items.filter(\.isUnread)
        let earlier = store.items.filter { !$0.isUnread }
        return VStack(alignment: .leading, spacing: HomeLayout.sectionGap) {
            if !fresh.isEmpty { group("messages.new", fresh) }
            if !earlier.isEmpty { group(fresh.isEmpty ? "messages.title" : "messages.earlier", earlier) }
        }
    }

    private func group(_ title: LocalizedStringKey, _ rows: [DoctorMessage]) -> some View {
        NirGroup(header: title) {
            ForEach(rows) { m in
                Button { Haptic.selection(); opened = m } label: { MessageRow(message: m) }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("message-\(store.items.firstIndex(of: m) ?? 0)")
            }
        }
    }
}

private struct MessageRow: View {
    let message: DoctorMessage

    var body: some View {
        ListRow(title: Text(verbatim: DoctorMessage.plain(message.title) ?? ""), subtitle: Text(verbatim: message.previewText), unread: message.isUnread,
                leading: { IconDisc(symbol: message.kindIcon) },
                trailing: { Text(verbatim: message.whenText).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(1); Chevron() })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: (message.isUnread ? L.t("messages.a11y.unread") + ". " : "") + (DoctorMessage.plain(message.title) ?? "")))
        .accessibilityValue(Text(verbatim: [message.previewText, message.sender, message.whenText].compactMap { $0 }.joined(separator: ". ")))
        .accessibilityHint(Text("messages.a11y.hint"))
        .accessibilityAddTraits(.isButton)
    }
}

/// One message in full. Opening it marks it read. The words are plain text, never markup or a link.
struct MessageDetailView: View {
    let id: String
    @Environment(MessagesStore.self) private var store

    private var message: DoctorMessage? { store.items.first { $0.id == id } }

    var body: some View {
        ScreenScroll(spacing: KitLayout.stackGap) {
            if let m = message {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: DoctorMessage.plain(m.title) ?? "")
                        .font(.display(28, relativeTo: .title)).tracking(-28 * 0.01)
                        .foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: m.metaLine).font(.ui(14, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 6)
                Text(verbatim: DoctorMessage.plain(m.body) ?? "")
                    .font(.ui(17, relativeTo: .body)).lineSpacing(3)
                    .foregroundStyle(NirColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                if m.agentAssisted == true { StateChip(.draft, "messages.assisted_chip") }
            } else {
                NirGroup { EmptyState("messages.gone").padding(.vertical, 8) }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task(id: id) { store.markRead(id) }
    }
}
