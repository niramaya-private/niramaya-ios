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

private extension ThreadMessage {
    var asConversation: ConversationMessage { ConversationMessage(id: id, sender: sender, body: body, createdAt: createdAt, readAt: readAt) }
}

/// The conversation list: one row per person the patient talks with. Reads GET /api/me/messages; a server that does not have it yet
/// answers with the older per doctor list, mapped to the same rows. Reorders and shows unread dots as events arrive.
@Observable @MainActor
final class ThreadsStore {
    var threads: [ConversationSummary] = []
    var loaded = false
    var failed = false
    var unreadTotal: Int { threads.reduce(0) { $0 + $1.unread } }

    func load() async {
        #if DEBUG
        if DebugFakes.convo { threads = DebugFakes.summaries; loaded = true; failed = false; return }
        #endif
        do { threads = try await APIClient.shared.conversations(); failed = false }
        catch {
            if let old = try? await APIClient.shared.get("/api/patients/me/threads", as: [ThreadSummary].self) {
                threads = old.map { ConversationSummary(threadId: $0.doctor.id, counterpart: Counterpart(id: $0.doctor.id, name: $0.doctor.name, role: "doctor"), lastMessage: $0.lastMessage?.asConversation, unread: $0.unread) }
                failed = false
            } else { failed = true }
        }
        threads.sort { ($0.lastMessage?.createdAt ?? .distantPast) > ($1.lastMessage?.createdAt ?? .distantPast) }
        loaded = true
    }

    /// A new message arrived on the socket: update the row at once (the last words, the unread count, to the top), then reconcile.
    func apply(_ m: MessageNew) {
        guard let i = threads.firstIndex(where: { $0.threadId == m.threadId }) else { return }
        var row = threads.remove(at: i)
        row.lastMessage = ConversationMessage(id: m.messageId, sender: m.sender, body: m.preview, createdAt: m.createdAt, readAt: nil)
        row.unread = m.unread
        threads.insert(row, at: 0)
    }
    func reset() { threads = []; loaded = false; failed = false }
}

/// One conversation, live. Loads, marks the doctor's messages read, and follows the realtime events for this thread.
@Observable @MainActor
final class ThreadVM {
    let threadId: String
    let name: String?
    var messages: [ConversationMessage] = []
    var draft = ""
    var error: String?
    var sending = false
    var loaded = false

    init(threadId: String, name: String?) { self.threadId = threadId; self.name = name }

    func load() async {
        #if DEBUG
        if DebugFakes.convo { messages = DebugFakes.messages; loaded = true; return }
        #endif
        do {
            messages = try await APIClient.shared.conversation(threadId); error = nil
        } catch {
            if Task.isCancelled { return }
            if let old = try? await APIClient.shared.get("/api/patients/me/threads/\(threadId)?limit=50", as: [ThreadMessage].self) { messages = old.map(\.asConversation); self.error = nil }
            else { self.error = error.careText }
        }
        loaded = true
    }

    func markRead() async {
        guard messages.contains(where: { $0.fromDoctor && $0.readAt == nil }) else { return }
        #if DEBUG
        if DebugFakes.convo { DebugFakes.messages = DebugFakes.messages.map { var c = $0; if c.fromDoctor { c.readAt = c.readAt ?? Date() }; return c }; messages = DebugFakes.messages; return }
        #endif
        await APIClient.shared.markConversationRead(threadId)
        if (try? await APIClient.shared.conversation(threadId)) == nil { let _: Marked? = try? await APIClient.shared.post("/api/patients/me/threads/\(threadId)/read") }
    }

    /// The doctor read my messages: stamp them so "Seen" shows without a reload.
    func seen(at: Date) { messages = messages.map { var c = $0; if !c.fromDoctor && c.readAt == nil { c.readAt = at }; return c } }

    var lastMineSeen: String? {
        guard let m = messages.last(where: { !$0.fromDoctor }), m.readAt != nil else { return nil }
        return m.id
    }

    func send() async -> Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return false }
        sending = true; defer { sending = false }
        #if DEBUG
        if DebugFakes.convo {
            let m = ConversationMessage(id: "f\(DebugFakes.messages.count + 1)", sender: "patient", body: text, createdAt: Date(), readAt: nil)
            DebugFakes.messages.append(m); messages = DebugFakes.messages; draft = ""; Haptic.light(); return true
        }
        #endif
        do {
            let m: ConversationMessage
            do { m = try await APIClient.shared.sendConversationMessage(threadId, body: text) }
            catch let e as APIError where e.code == "NOT_FOUND" { m = try await APIClient.shared.post("/api/patients/me/threads/\(threadId)/messages", SendBody(body: text)) }
            messages.append(m); draft = ""; error = nil
            Haptic.light()
            return true
        } catch { self.error = error.careText; return false }
    }
}

/// A conversation with one person. Plain text only, oldest first, the box at the bottom. It listens to the realtime events: a new message
/// from the doctor appears, is marked read and the list glides to it; a read receipt shows Seen under my last message; a resync reloads.
struct ThreadView: View {
    let threadId: String
    let name: String?
    @Environment(BadgeStore.self) private var badges
    @Environment(ThreadsStore.self) private var threads
    @Environment(RealtimeClient.self) private var realtime
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var vm: ThreadVM
    @FocusState private var typing: Bool

    init(threadId: String, name: String?) { self.threadId = threadId; self.name = name; _vm = State(initialValue: ThreadVM(threadId: threadId, name: name)) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if vm.loaded && vm.messages.isEmpty && vm.error == nil { EmptyState("thread.empty").padding(.vertical, 24) }
                        ForEach(vm.messages) { m in bubble(m).id(m.id).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    }
                    .padding(.horizontal, KitLayout.gutter).padding(.vertical, 12)
                    .animation(reduce ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.12), value: vm.messages.count)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: vm.messages.count) { _, _ in
                    guard let last = vm.messages.last else { return }
                    withAnimation(reduce ? nil : .smooth(duration: 0.35)) { proxy.scrollTo(last.id, anchor: .bottom) }
                }
                .task(id: vm.loaded) { if let last = vm.messages.last { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
            composer
        }
        .background(NirColor.background.ignoresSafeArea())
        .navigationTitle(name ?? "").navigationBarTitleDisplayMode(.inline)
        .task {
            await vm.load(); await vm.markRead(); await threads.load(); await badges.refresh()
        }
        // Live: this task ends with the view. No polling loop.
        .task {
            for await e in realtime.events() {
                switch e {
                case .messageNew(let m) where m.threadId == threadId:
                    await vm.load(); await vm.markRead(); Haptic.light(); await threads.load(); await badges.refresh()
                case .messageRead(let r) where r.threadId == threadId && r.reader != "patient":
                    vm.seen(at: r.readAt)
                case .resync:
                    await vm.load(); await vm.markRead()
                default: break
                }
            }
        }
    }

    private func bubble(_ m: ConversationMessage) -> some View {
        VStack(alignment: m.fromDoctor ? .leading : .trailing, spacing: 2) {
            Text(verbatim: plainText(m.body) ?? "").font(.ui(16, relativeTo: .body)).foregroundStyle(m.fromDoctor ? NirColor.ink : NirColor.onAccent).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(m.fromDoctor ? NirColor.surface : NirColor.accent, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(m.fromDoctor ? NirColor.rule : Color.clear, lineWidth: 1))
            HStack(spacing: 6) {
                Text(verbatim: Day.dateTime(m.createdAt)).font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                if !m.fromDoctor && vm.lastMineSeen == m.id { Text("thread.seen").font(.ui(12, .uiStrong, relativeTo: .caption)).foregroundStyle(NirColor.accent).transition(.opacity) }
            }
        }
        .frame(maxWidth: .infinity, alignment: m.fromDoctor ? .leading : .trailing)
        .padding(.leading, m.fromDoctor ? 0 : 40).padding(.trailing, m.fromDoctor ? 40 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: (m.fromDoctor ? (name ?? "") : L.t("thread.you")) + ". " + (plainText(m.body) ?? "") + ". " + Day.dateTime(m.createdAt) + (!m.fromDoctor && vm.lastMineSeen == m.id ? ". " + L.t("thread.seen") : "")))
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
                    Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).symbolEffect(.bounce, value: vm.messages.count).foregroundStyle(NirColor.onAccent).frame(width: 44, height: 44)
                        .background(NirColor.ink, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous)).opacity(vm.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.sending ? 0.4 : 1)
                }
                .buttonStyle(.kitPress).disabled(vm.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.sending)
                .accessibilityLabel(Text("thread.send")).accessibilityIdentifier("thread-send")
            }
        }
        .padding(.horizontal, KitLayout.gutter).padding(.vertical, 10)
        .background(NirColor.background)
        .overlay(alignment: .top) { KitHairline() }
    }
}
