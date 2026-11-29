import SwiftUI

struct TaskRow: View {
    let task: CareTask
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AdaptiveStack(spacing: 8, alignment: .firstTextBaseline) {
                Text(verbatim: plainText(task.title) ?? "").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if task.isOverdue { StatusTag(key: "task.overdue", .dashed) }
                else if task.isDone { StatusTag(key: task.late == true ? "task.done_late" : "task.done", .solid) }
                else if task.state != "open" { StatusTag(verbatim: task.stateText, .quiet) }
            }
            Text(verbatim: [task.doctor?.name, L.t("task.due", Day.dateTime(task.dueAt))].compactMap { $0 }.joined(separator: " \u{00B7} ")).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            if let i = plainText(task.instructions), !i.isEmpty { Text(verbatim: i).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
            if task.isDone {
                if let r = task.reading?.text { Text(verbatim: [task.measureType.map(MeasureType.label), r].compactMap { $0 }.joined(separator: ": ")).font(.figure(14, relativeTo: .footnote)).foregroundStyle(NirColor.ink) }
                if let n = plainText(task.completionNote), !n.isEmpty { Text(verbatim: n).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12).contentShape(Rectangle())
    }
}

/// Follow-up tasks from the doctor: late ones first, then open, then done. Tapping an open one completes it.
struct TasksView: View {
    @Environment(TasksStore.self) private var store
    @Environment(BadgeStore.self) private var badges
    @State private var completing: CareTask?

    private var todo: Int { store.overdue.count + store.open.count }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("task.title", subtitle: "task.sub", icon: "checklist")
            if let e = store.error { Notice(verbatim: e, severity: .info) { Task { await store.load() } } }
            if !store.loaded { SkeletonList(rows: 3) }
            else if store.items.isEmpty && store.error == nil { FriendlyEmpty(symbol: "checklist", title: "task.empty", reason: "task.empty.reason") }
            else {
                SummaryHero(headline: L.t("task.hero.todo", todo), caption: L.t("task.hero.overdue", store.overdue.count),
                            detail: nil, progress: Double(store.done.count) / Double(max(1, store.items.count)), icon: todo == 0 ? "checkmark" : nil)
                group("task.section.overdue", store.overdue, openable: true, index: 2)
                group("task.section.open", store.open, openable: true, index: 3)
                group("task.section.done", store.done, openable: false, index: 4)
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await store.load(); await badges.refresh() }
        .refreshable { await store.load(); await badges.refresh() }
        .onRealtime { e in switch e { case .notification, .taskUpdate, .resync: await store.load(); await badges.refresh(); default: break } }
        .sheet(item: $completing) { t in CompleteTaskSheet(task: t) }
    }

    @ViewBuilder private func group(_ title: LocalizedStringKey, _ rows: [CareTask], openable: Bool, index: Int) -> some View {
        if !rows.isEmpty {
            PageSection(title: title, caption: "\(rows.count)", index: index) {
                ForEach(rows) { t in
                    HStack(alignment: .top, spacing: 4) {
                        Button { if openable { Haptic.selection(); completing = t } } label: { checkCircle(t).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.kitPress).disabled(!openable).accessibilityLabel(Text(verbatim: plainText(t.title) ?? ""))
                            .accessibilityHint(Text(openable ? "task.complete.hint" : ""))
                        if openable {
                            Button { Haptic.selection(); completing = t } label: { TaskRow(task: t) }.buttonStyle(.kitPress)
                        } else { TaskRow(task: t) }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder private func checkCircle(_ t: CareTask) -> some View {
        ZStack {
            if t.isDone {
                Circle().fill(NirColor.accent).frame(width: 28, height: 28)
                CheckStroke().stroke(NirColor.onAccent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).frame(width: 12, height: 9)
            } else if t.isOverdue {
                Circle().strokeBorder(NirColor.ink, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])).frame(width: 28, height: 28)
            } else { Circle().strokeBorder(NirColor.line, lineWidth: 1.5).frame(width: 28, height: 28) }
        }
        .padding(.top, 8)
    }
}

struct CompleteTaskSheet: View {
    let task: CareTask
    @Environment(TasksStore.self) private var store
    @Environment(BadgeStore.self) private var badges
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    @State private var v1 = ""
    @State private var v2 = ""
    @State private var error: String?
    @State private var busy = false

    private func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }

    var body: some View {
        NirSheet(title: "task.complete.title") {
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                NirGroup { TaskRow(task: task) }
                if let t = task.measureType {
                    let unit = MeasureType.unit(t)
                    Field(label: LocalizedStringKey(stringLiteral: MeasureType.label(t)), text: $v1, mono: true, keyboard: .decimalPad, unit: unit, id: "task-value")
                    if MeasureType.needsSecond(t) { Field(label: "task.value2", text: $v2, mono: true, keyboard: .decimalPad, unit: unit, id: "task-value2") }
                }
                MultilineField(label: "task.note", text: $note, limit: 500, minHeight: 72)
                if let error { Notice(verbatim: error, severity: .info) }
                Button { Task { await send() } } label: { Text("task.mark_done").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).disabled(busy || !valid).accessibilityIdentifier("task-done")
            }
        }
    }

    /// A reading is optional: both boxes empty is fine, a half filled pair or text that is not a number is not.
    private var valid: Bool {
        guard let t = task.measureType else { return true }
        if v1.isEmpty && v2.isEmpty { return true }
        if number(v1) == nil { return false }
        if MeasureType.needsSecond(t) { return number(v2) != nil }
        return true
    }

    private func send() async {
        busy = true; defer { busy = false }
        do {
            try await store.complete(task, note: note, value: task.measureType == nil ? nil : number(v1), value2: task.measureType.flatMap { MeasureType.needsSecond($0) ? number(v2) : nil })
            await badges.refresh(); dismiss()
        } catch { self.error = error.careText }
    }
}
