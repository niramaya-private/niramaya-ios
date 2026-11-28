import SwiftUI

struct ThreadMessage: Decodable, Identifiable, Hashable {
    let id: String
    let sender: String
    let body: String
    let createdAt: Date
    let readAt: Date?
    var fromDoctor: Bool { sender == "doctor" }
}

/// One conversation per treating doctor.
struct ThreadSummary: Decodable, Identifiable, Hashable {
    let doctor: CarePerson
    let lastMessage: ThreadMessage?
    let unread: Int
    var id: String { doctor.id }
}

private struct SendBody: Encodable { let body: String }
private struct Marked: Decodable { let marked: Int? }

@Observable @MainActor
final class ThreadsStore {
    var threads: [ThreadSummary] = []
    var loaded = false
    var failed = false
    var unreadTotal: Int { threads.reduce(0) { $0 + $1.unread } }

    func load() async {
        do { threads = try await APIClient.shared.get("/api/patients/me/threads", as: [ThreadSummary].self); failed = false }
        catch { failed = true }
        loaded = true
    }
    func reset() { threads = []; loaded = false; failed = false }
}

@Observable @MainActor
final class ThreadVM {
    let doctor: CarePerson
    var messages: [ThreadMessage] = []
    var draft = ""
    var error: String?
    var sending = false
    var loaded = false

    init(doctor: CarePerson) { self.doctor = doctor }

    func load() async {
        do { messages = try await APIClient.shared.get("/api/patients/me/threads/\(doctor.id)?limit=50", as: [ThreadMessage].self); error = nil }
        catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    func markRead() async {
        guard messages.contains(where: { $0.fromDoctor && $0.readAt == nil }) else { return }
        let _: Marked? = try? await APIClient.shared.post("/api/patients/me/threads/\(doctor.id)/read")
    }

    func send() async -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return false }
        sending = true; defer { sending = false }
        do {
            let m: ThreadMessage = try await APIClient.shared.post("/api/patients/me/threads/\(doctor.id)/messages", SendBody(body: text))
            messages.append(m); draft = ""; error = nil
            Haptic.light()
            return true
        } catch { self.error = error.careText; return false }
    }
}

/// A conversation with one doctor. Plain text only, oldest first, the box at the bottom. A rate limit or a refusal is one short line and the text stays in the box.
struct ThreadView: View {
    let doctor: CarePerson
    @Environment(BadgeStore.self) private var badges
    @Environment(ThreadsStore.self) private var threads
    @State private var vm: ThreadVM
    @FocusState private var typing: Bool

    init(doctor: CarePerson) { self.doctor = doctor; _vm = State(initialValue: ThreadVM(doctor: doctor)) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if vm.loaded && vm.messages.isEmpty && vm.error == nil { EmptyState("thread.empty").padding(.vertical, 24) }
                        ForEach(vm.messages) { m in bubble(m).id(m.id) }
                    }
                    .padding(.horizontal, KitLayout.gutter).padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.messages.count) { _, _ in if let last = vm.messages.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                .task(id: vm.loaded) { if let last = vm.messages.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            composer
        }
        .background(NirColor.background.ignoresSafeArea())
        .navigationTitle(doctor.name ?? "").navigationBarTitleDisplayMode(.inline)
        .task {
            await vm.load(); await vm.markRead(); await threads.load(); await badges.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                await vm.load(); await vm.markRead()
            }
        }
    }

    private func bubble(_ m: ThreadMessage) -> some View {
        VStack(alignment: m.fromDoctor ? .leading : .trailing, spacing: 2) {
            Text(verbatim: plainText(m.body) ?? "").font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(m.fromDoctor ? NirColor.surface : NirColor.mint, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous).strokeBorder(m.fromDoctor ? NirColor.rule : Color.clear, lineWidth: 1))
            Text(verbatim: Day.dateTime(m.createdAt)).font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
        }
        .frame(maxWidth: .infinity, alignment: m.fromDoctor ? .leading : .trailing)
        .padding(.leading, m.fromDoctor ? 0 : 40).padding(.trailing, m.fromDoctor ? 40 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: (m.fromDoctor ? (doctor.name ?? "") : L.t("thread.you")) + ". " + (plainText(m.body) ?? "") + ". " + Day.dateTime(m.createdAt)))
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let e = vm.error { Text(verbatim: e).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("thread-error") }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("", text: $vm.draft, prompt: Text("thread.placeholder").foregroundStyle(NirColor.dim), axis: .vertical)
                    .lineLimit(1...5).font(.ui(16)).focused($typing)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(typing ? NirColor.ink : NirColor.line, lineWidth: typing ? 2 : 1))
                    .accessibilityLabel(Text("thread.placeholder")).accessibilityIdentifier("thread-field")
                    .onChange(of: vm.draft) { _, new in if new.count > 1000 { vm.draft = String(new.prefix(1000)) } }
                Button { Task { _ = await vm.send() } } label: {
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(NirColor.onAccent).frame(width: 44, height: 44)
                        .background(NirColor.ink, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous)).opacity(vm.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.sending ? 0.4 : 1)
                }
                .buttonStyle(.plain).disabled(vm.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.sending)
                .accessibilityLabel(Text("thread.send")).accessibilityIdentifier("thread-send")
            }
        }
        .padding(.horizontal, KitLayout.gutter).padding(.vertical, 10)
        .background(NirColor.background)
        .overlay(alignment: .top) { KitHairline() }
    }
}
