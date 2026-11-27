import SwiftUI

struct TaskReading: Decodable, Hashable {
    let type: String?
    let value: Double?
    let value2: Double?
    let unit: String?
    let measuredAt: Date?
    let flag: String?

    var text: String? {
        guard let v = value else { return nil }
        let n = NumberFormatter(); n.maximumFractionDigits = 1; n.locale = L.locale
        let a = n.string(from: v as NSNumber) ?? "\(v)"
        let b = value2.flatMap { n.string(from: $0 as NSNumber) }
        return [b.map { "\(a)/\($0)" } ?? a, unit].compactMap { $0 }.joined(separator: " ")
    }
}

/// A follow-up from a doctor. `state` is decided by the API: open, overdue, done, cancelled. Any other word is shown as unknown.
struct CareTask: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let instructions: String?
    let dueAt: Date
    let measureType: String?
    let state: String
    let stateKey: String?
    let late: Bool?
    let completedAt: Date?
    let completionNote: String?
    let reading: TaskReading?
    let doctor: CarePerson?

    var isDone: Bool { state == "done" }
    var isOverdue: Bool { state == "overdue" }
    var isOpen: Bool { state == "open" || state == "overdue" }
    var stateText: String { L.t(stateKey ?? "care.task.state.\(state)") }
}

enum MeasureType {
    static func label(_ t: String) -> String { let k = "task.measure.\(t)"; let s = L.t(k); return s == k ? t : s }
    static func unit(_ t: String) -> String? { let k = "task.unit.\(t)"; let s = L.t(k); return s == k ? nil : s }
    static func needsSecond(_ t: String) -> Bool { t == "blood_pressure" }
}

private struct ReadingBody: Encodable { let value: Double; let value2: Double? }
private struct CompleteBody: Encodable { let note: String?; let reading: ReadingBody? }

@Observable @MainActor
final class TasksStore {
    var items: [CareTask] = []
    var loaded = false
    var error: String?

    var overdue: [CareTask] { items.filter(\.isOverdue).sorted { $0.dueAt < $1.dueAt } }
    var open: [CareTask] { items.filter { $0.state == "open" }.sorted { $0.dueAt < $1.dueAt } }
    var done: [CareTask] { items.filter(\.isDone).sorted { ($0.completedAt ?? $0.dueAt) > ($1.completedAt ?? $1.dueAt) } }
    /// What belongs on Today: late, or due before the day ends.
    var dueNow: [CareTask] {
        let end = Calendar.current.startOfDay(for: Date()).addingTimeInterval(86400)
        return items.filter { $0.isOpen && $0.dueAt < end }.sorted { $0.dueAt < $1.dueAt }
    }

    func load() async {
        do { items = try await APIClient.shared.get("/api/patients/me/tasks", as: [CareTask].self); error = nil }
        catch { if Task.isCancelled { return }; self.error = error.careText }
        loaded = true
    }

    func complete(_ t: CareTask, note: String, value: Double?, value2: Double?) async throws {
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let _: CareTask = try await APIClient.shared.post("/api/patients/me/tasks/\(t.id)/complete", CompleteBody(note: n.isEmpty ? nil : n, reading: value.map { ReadingBody(value: $0, value2: value2) }))
        Haptic.success()
        await load()
    }

    func reset() { items = []; loaded = false; error = nil }
}
