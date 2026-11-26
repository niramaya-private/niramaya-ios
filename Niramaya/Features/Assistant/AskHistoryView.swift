import SwiftUI

/// Earlier conversations: grouped by day, searchable, swipe to delete with Undo. Tap one to continue it.
struct AskHistoryView: View {
    let history: AskHistory
    var open: (AskConversation) -> Void
    var newChat: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var undo: AskConversation?
    @State private var undoTask: Task<Void, Never>?

    private var filtered: [AskConversation] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return history.all }
        return history.all.filter { c in c.turns.contains { $0.question.lowercased().contains(q) || $0.spokenText.lowercased().contains(q) } }
    }

    private var days: [(day: Date, items: [AskConversation])] {
        let cal = Calendar.current
        let g = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.updatedAt) }
        return g.keys.sorted(by: >).map { ($0, g[$0]!.sorted { $0.updatedAt > $1.updatedAt }) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("ask.history").font(.display(26, relativeTo: .title2)).foregroundStyle(NirColor.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { Haptic.selection(); newChat(); dismiss() } label: { Label("ask.new", systemImage: "square.and.pencil") }.buttonStyle(.kit(.quiet))
                    .accessibilityIdentifier("history-new")
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.ink)
                        .frame(width: NirSpace.chip, height: NirSpace.chip).overlay(Circle().strokeBorder(NirColor.ink, lineWidth: 1)).nirTapTarget()
                }.buttonStyle(.plain).accessibilityLabel(Text("common.close"))
            }
            .padding(.horizontal, KitLayout.gutter).padding(.top, 24).padding(.bottom, 12)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.dim)
                TextField("", text: $query, prompt: Text("ask.history.search").foregroundStyle(NirColor.dim)).font(.ui(15)).foregroundStyle(NirColor.ink).tint(NirColor.pine)
                    .submitLabel(.search).accessibilityIdentifier("history-search")
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(NirColor.dim) }.buttonStyle(.plain).accessibilityLabel(Text("common.clear")) }
            }
            .padding(.horizontal, 14).frame(height: 44).background(NirColor.surface, in: Capsule()).overlay(Capsule().strokeBorder(NirColor.line, lineWidth: 1))
            .padding(.horizontal, KitLayout.gutter).padding(.bottom, 8)

            if days.isEmpty {
                VStack(spacing: 10) {
                    AskAvatar(size: 48)
                    Text(query.isEmpty ? "ask.history.empty" : "ask.history.none").font(.ui(15)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(days, id: \.day) { d in
                        Section {
                            ForEach(d.items) { c in row(c) }
                        } header: {
                            Text(verbatim: AskFmt.day(d.day)).font(.ui(12, .uiStrong, relativeTo: .caption)).textCase(.uppercase).tracking(0.8).foregroundStyle(NirColor.dim2)
                        }
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListHeaderHeight, 8)
            }
        }
        .overlay(alignment: .bottom) {
            if undo != nil {
                Toast(message: L.t("ask.history.deleted"), actionTitle: "common.undo") {
                    if let c = undo { history.restore(c) }
                    undoTask?.cancel(); undo = nil; Haptic.light()
                }
                .padding(.bottom, 20).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: undo?.id)
        .background(NirColor.background.ignoresSafeArea())
        .presentationDragIndicator(.visible).presentationBackground(NirColor.background)
    }

    private func row(_ c: AskConversation) -> some View {
        Button { Haptic.selection(); open(c); dismiss() } label: {
            HStack(spacing: 12) {
                AskAvatar(size: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: c.title).font(.ui(15.5, .uiMedium)).foregroundStyle(NirColor.ink).lineLimit(2).multilineTextAlignment(.leading)
                    Text(verbatim: L.t("ask.history.count", c.turns.count) + "  " + Fmt.time(c.updatedAt)).font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(NirColor.dim)
            }
            .frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear).listRowSeparatorTint(NirColor.rule)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { delete(c) } label: { Label("common.delete", systemImage: "trash") }
        }
        .accessibilityIdentifier("history-row")
    }

    private func delete(_ c: AskConversation) {
        history.remove(c.id); undo = c; Haptic.warning()
        undoTask?.cancel()
        undoTask = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { undo = nil } }
    }
}
