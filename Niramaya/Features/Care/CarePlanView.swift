import SwiftUI

/// The doctor's care plan as its own page: a progress ring, the steps still to do (tick one when done), and the finished ones.
struct CarePlanView: View {
    @State private var items: [CareItem] = []
    @State private var loaded = false
    @State private var error: String?
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var open: [CareItem] { items.filter { $0.status == "pending" } }
    private var done: [CareItem] { items.filter { $0.status == "done" || $0.status == "received" } }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("care.title", subtitle: "careplan.sub", icon: "list.bullet.clipboard")
            if let e = error { Notice(verbatim: e, severity: .info) { Task { await load() } } }
            if !loaded { SkeletonList(rows: 3) }
            else if items.isEmpty { FriendlyEmpty(symbol: "list.bullet.clipboard", title: "care.none", reason: "care.none.reason") }
            else {
                SummaryHero(headline: L.t("careplan.hero", done.count, items.count), caption: open.isEmpty ? L.t("careplan.all_done") : L.t("care.open_count", open.count),
                            progress: Double(done.count) / Double(max(1, items.count)), icon: open.isEmpty ? "checkmark" : nil)
                if !open.isEmpty { PageSection(title: "careplan.todo", caption: "\(open.count)", index: 2) { ForEach(open) { row($0) } } }
                if !done.isEmpty { PageSection(title: "careplan.done", caption: "\(done.count)", index: 3) { ForEach(done) { row($0) } } }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .onRealtime { e in switch e { case .notification, .taskUpdate, .resync: await load(); default: break } }
    }

    private func load() async {
        do { items = try await APIClient.shared.get("/api/patients/me/care-plan", as: CarePlan.self).items; error = nil } catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    private func complete(_ i: CareItem) async {
        Haptic.success()
        withAnimation(reduce ? nil : .spring(duration: 0.35, bounce: 0.2)) {
            if let n = items.firstIndex(where: { $0.id == i.id }) {
                let old = items[n]; items[n] = CareItem(id: old.id, kind: old.kind, text: old.text, status: "done", dueOn: old.dueOn)
            }
        }
        do { try await APIClient.shared.fire("PATCH", "/api/care-items/\(i.id)", body: ["status": "done"]) }
        catch { self.error = error.careText; await load() }
    }

    private func row(_ i: CareItem) -> some View {
        let isDone = i.status == "done" || i.status == "received"
        let text = i.kind == "follow_up" ? L.t("care.kind.follow_up") : i.text
        var sub = i.kind == "follow_up" ? "" : L.t("care.kind." + i.kind)
        if let due = i.dueOn, i.status == "pending" { sub += (sub.isEmpty ? "" : " \u{00B7} ") + L.t("care.due", due.formatted(date: .abbreviated, time: .omitted)) }
        else if i.status == "received" { sub += " \u{00B7} " + L.t("care.status.received") }
        return HStack(spacing: 4) {
            Button { if !isDone && i.kind != "test" { Task { await complete(i) } } } label: {
                ZStack {
                    if isDone {
                        Circle().fill(NirColor.accent).frame(width: 28, height: 28)
                        CheckStroke().stroke(NirColor.onAccent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).frame(width: 12, height: 9)
                    } else { Circle().strokeBorder(i.kind == "test" ? NirColor.line.opacity(0.5) : NirColor.line, lineWidth: 1.5).frame(width: 28, height: 28) }
                }.frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.kitPress).disabled(isDone || i.kind == "test")
            .accessibilityLabel(Text(verbatim: text)).accessibilityValue(Text(isDone ? "care.status.done" : "dose.later")).accessibilityHint(Text(isDone || i.kind == "test" ? "" : L.t("care.mark_done")))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: text).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(isDone ? NirColor.dim2 : NirColor.ink).fixedSize(horizontal: false, vertical: true)
                if !sub.isEmpty { Text(verbatim: sub).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
        }
        .padding(.vertical, 8).frame(minHeight: 60)
        .nirSwipe(leading: (isDone || i.kind == "test") ? nil : SwipeAct(icon: "checkmark", label: "care.mark_done") { Task { await complete(i) } })
    }
}
