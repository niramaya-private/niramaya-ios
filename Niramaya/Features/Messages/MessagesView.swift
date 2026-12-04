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
        return Date().timeIntervalSince(d) < 7 * 86400 ? Fmt.ago(d) : Fmt.dayMonth(d)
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

/// The inbox: updates from the doctor, newest first. Plain text only.
struct MessagesView: View {
    @Environment(MessagesStore.self) private var store
    @Environment(AppState.self) private var app
    @State private var opened: DoctorMessage?
    @State private var didAutoOpen = false

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("messages.title", meta: store.unread > 0 ? L.t("messages.unread_count", store.unread) : nil)
            if store.stale { staleNote }
            if !store.loaded {
                SkeletonList(rows: 3)
            } else if store.items.isEmpty {
                // Never loaded and offline: say so (the note above), do not claim the inbox is empty.
                if !(store.stale && store.lastLoaded == nil) { empty }
            } else {
                list
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $opened) { m in MessageDetailView(id: m.id) }
        .task {
            if !store.loaded { await store.load(offline: app.offline) }
            #if DEBUG
            if Launch.open == "messagedetail", !didAutoOpen {
                didAutoOpen = true
                let i = Int(Launch.value("-msgindex") ?? "0") ?? 0
                if store.items.indices.contains(i) { opened = store.items[i] }
            }
            #endif
        }
        .refreshable { await store.load(offline: app.offline) }
    }

    @ViewBuilder private var staleNote: some View {
        Notice(verbatim: store.lastLoaded.map { L.t("messages.offline_saved", Fmt.time($0)) } ?? L.t("messages.offline_none"))
    }

    private var empty: some View {
        EmptyCard("messages.empty", message: "messages.empty.sub")
    }

    private var list: some View {
        let fresh = store.items.filter(\.isUnread)
        let earlier = store.items.filter { !$0.isUnread }
        return VStack(alignment: .leading, spacing: HomeLayout.sectionGap) {
            if !fresh.isEmpty { group("messages.new", fresh, tint: NirColor.hero) }
            if !earlier.isEmpty { group(fresh.isEmpty ? "messages.title" : "messages.earlier", earlier, tint: nil) }
        }
    }

    private func group(_ title: LocalizedStringKey, _ rows: [DoctorMessage], tint: Color?) -> some View {
        HomeSection(header: SectionHeader(title, caption: "\(rows.count)")) {
            NirCard(tint: tint) {
                RowGroupLess {
                    ForEach(rows) { m in
                        Button { Haptic.selection(); opened = m } label: { MessageRow(message: m) }
                            .buttonStyle(.kitPress)
                            .accessibilityIdentifier("message-\(store.items.firstIndex(of: m) ?? 0)")
                    }
                }
            }
        }
    }
}

private struct MessageRow: View {
    let message: DoctorMessage

    var body: some View {
        ListRow(title: Text(verbatim: DoctorMessage.plain(message.title) ?? ""), subtitle: Text(verbatim: message.previewText + "\n" + message.metaLine), unread: message.isUnread,
                leading: { IconDisc(symbol: message.kindIcon, fill: message.isUnread ? NirColor.surface : NirColor.wash) }, trailing: { Chevron() })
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
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TagChip(text: Text(m.kindKey), icon: m.kindIcon)
                        Text(verbatim: m.whenText).font(.ui(14, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    }
                    Text(verbatim: DoctorMessage.plain(m.title) ?? "")
                        .font(.display(28, relativeTo: .title)).tracking(-28 * 0.01)
                        .foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let s = m.sender {
                        Text(L.t("messages.from", s)).font(.ui(15, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.bottom, 6)
                KitPanel(padding: 20) {
                    Text(verbatim: DoctorMessage.plain(m.body) ?? "")
                        .font(.ui(17, relativeTo: .body)).lineSpacing(2)
                        .foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if m.agentAssisted == true {
                    Notice("messages.assisted", severity: .info)
                }
            } else {
                KitPanel { EmptyState("messages.gone") }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task(id: id) { store.markRead(id) }
    }
}

/// The calm row on Today: an update from the doctor is waiting. Never above a safety question.
struct MessagesBanner: View {
    @Environment(MessagesStore.self) private var store
    @Environment(AppState.self) private var app

    var body: some View {
        if let first = store.firstUnread {
            Button { Haptic.selection(); app.showMessages() } label: {
                HStack(alignment: .center, spacing: NirSpace.x12) {
                    Image(systemName: "envelope.fill").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(NirColor.onField)
                        .frame(width: 36, height: 36).background(NirColor.blue, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("messages.banner.title").font(.ui(16, .uiStrong, relativeTo: .body)).foregroundStyle(NirColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: bannerLine(first)).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Chevron()
                }
                .padding(NirSpace.x14)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .nativeCard()
                .contentShape(Rectangle())
            }
            .buttonStyle(.kitPress)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("messages.banner.title"))
            .accessibilityValue(Text(verbatim: bannerLine(first)))
            .accessibilityHint(Text("messages.banner.hint"))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("messages-banner")
        }
    }

    private func bannerLine(_ first: DoctorMessage) -> String {
        let t = DoctorMessage.plain(first.title) ?? ""
        return store.unread > 1 ? L.t("messages.banner.more", t, store.unread - 1) : t
    }
}
