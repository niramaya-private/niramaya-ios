import SwiftUI

/// System items in the one bottom sheet: dose reminders, results released, appointment changes, refill decisions, tasks. Grouped by day,
/// newest first. Tap opens the thing it is about (the API's `target`) and marks it read. Conversations are not here: they are the Messages tab.
struct NotificationsSheet: View {
    @Environment(NotificationsStore.self) private var store
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    private var groups: [(day: Date, items: [AppNotification])] {
        let cal = Calendar.current
        let d = Dictionary(grouping: store.items) { cal.startOfDay(for: $0.createdAt) }
        return d.keys.sorted(by: >).map { ($0, d[$0]!.sorted { $0.createdAt > $1.createdAt }) }
    }

    private var title: some View {
        Text("notif.title").font(.display(26, relativeTo: .title2)).tracking(-0.3).foregroundStyle(NirColor.ink).lineLimit(1).fixedSize(horizontal: true, vertical: false).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var markAll: some View {
        if store.unread > 0 {
            Button { Haptic.selection(); store.markAllRead() } label: { Text("notif.mark_all").font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.accent).lineLimit(1).fixedSize().frame(minHeight: 44).padding(.horizontal, 4).contentShape(Rectangle()) }
                .buttonStyle(.kitPress)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: 8); markAll }
                VStack(alignment: .leading, spacing: 0) { title; markAll }
            }
            if !store.loaded {
                VStack(spacing: 10) { ForEach(0..<3, id: \.self) { _ in NirSkeletonCard(height: 64) } }
            } else if store.failed && store.items.isEmpty {
                Notice(verbatim: L.t("notif.failed"), severity: .info) { Task { await store.load() } }
            } else if store.items.isEmpty {
                FriendlyEmpty(symbol: "bell", title: "notif.empty.title", reason: "notif.empty")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(groups, id: \.day) { g in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: dayTitle(g.day)).font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.6).textCase(.uppercase).foregroundStyle(NirColor.dim)
                                VStack(spacing: 0) {
                                    ForEach(Array(g.items.enumerated()), id: \.element.id) { n, item in
                                        if n > 0 { KitHairline() }
                                        row(item)
                                    }
                                }
                                .padding(.horizontal, 14).nirLayered()
                            }
                        }
                    }
                    .padding(.bottom, 20)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.horizontal, KitLayout.gutter).padding(.top, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { if !store.loaded { await store.load() } }
    }

    private func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return L.t("notif.today") }
        if cal.isDateInYesterday(d) { return L.t("notif.yesterday") }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(L.locale))
    }

    private func icon(_ n: AppNotification) -> String {
        switch n.kind {
        case let k where k.hasPrefix("appointment"): "calendar"
        case "refill_decided": "pills"
        case "task_assigned": "checklist"
        case "summary_released": "doc.text"
        case "doctor_update": "stethoscope"
        case "referral_update": "arrow.triangle.branch"
        default: "bell"
        }
    }

    private func row(_ n: AppNotification) -> some View {
        Button { if !NirSwipe.active { open(n) } } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon(n)).font(.system(size: 15, weight: .semibold)).foregroundStyle(NirColor.accent)
                    .frame(width: 36, height: 36).background(NirColor.mintSoft, in: Circle()).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: n.text).font(.ui(15, n.unread ? .uiStrong : .ui, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    Text(verbatim: Fmt.time(n.createdAt)).font(.nir(.mono, size: 12, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                }
                Spacer(minLength: 4)
                if n.unread { Circle().fill(NirColor.accent).frame(width: 9, height: 9).padding(.top, 6).accessibilityHidden(true) }
            }
            .padding(.vertical, 12).frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.kitPress)
        .nirSwipe(leading: n.unread ? SwipeAct(icon: "checkmark.circle", label: "notif.mark_read") { Haptic.light(); store.markRead(n.id) } : nil)
        .accessibilityLabel(Text(verbatim: (n.unread ? L.t("messages.a11y.unread") + ". " : "") + n.text))
    }

    /// Mark read, close the sheet, then go to the screen the item is about.
    private func open(_ n: AppNotification) {
        Haptic.selection()
        store.markRead(n.id)
        guard let screen = n.target?.screen.lowercased() else { return }
        dismiss()
        // The screens the API emits (app/notifications): update, appointment, refill, task, referral. Anything newer is ignored: the sheet already said it.
        switch screen {
        case "appointment": app.care = .appointments; app.tab = 2      // Care opens the appointments screen
        case "task", "referral": app.tab = 2; app.careLink = screen   // Care, then the tasks or referrals screen
        case "refill": app.tab = 1; app.careLink = screen            // Medicines, then Refill requests
        case "prescription": app.care = .prescriptions; app.tab = 2; app.careLink = "records"   // Care, Your records, Prescriptions
        case "records": app.care = n.kind == "result_released" ? .results : .records; app.tab = 2; app.careLink = "records"
        case "update": break                                         // a doctor update: its words are the notification, there is no screen
        default: break
        }
    }
}
