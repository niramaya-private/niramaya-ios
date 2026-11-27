import Foundation
import Observation

// What is connected to this patient, as GET /api/patients/me/connections reports it (spec 0040).
// Real rows only: an empty list means nothing is connected, a failed read means Unknown, never a made up row.

struct DataFlow: Decodable, Identifiable, Hashable {
    let kind: String
    let count: Int
    let lastAt: Date?
    var id: String { kind }
}

struct DeskDevice: Decodable, Identifiable, Hashable {
    let grantId: String
    let deviceName: String
    let doctorName: String?
    let connectedSince: Date
    let lastActivityAt: Date?
    let grantExpiresAt: Date?
    let endedAt: Date?
    let active: Bool
    let scopes: [String]
    let dataFlowing: [DataFlow]
    var id: String { grantId }
}

struct HealthSourceType: Decodable, Identifiable, Hashable {
    let type: String
    let latestAt: Date?
    let readings7d: Int
    var id: String { type }
}

struct HealthSource: Decodable, Identifiable, Hashable {
    let source: String
    let firstAt: Date?
    let lastSampleAt: Date?
    let lastSyncedAt: Date?
    let samples: Int
    let types: [HealthSourceType]
    var id: String { source }
}

struct ConnectionsSnapshot: Decodable {
    let deskDevices: [DeskDevice]
    let healthSources: [HealthSource]
    let deskStatus: String
    let healthStatus: String
    let status: String
}

@Observable @MainActor
final class ConnectionsStore {
    var snapshot: ConnectionsSnapshot?
    var loaded = false
    /// The last read failed: the screen says Unknown instead of Not connected.
    var failed = false
    var error: String?
    var busy = false

    func load(offline: Bool) async {
        guard !offline else { failed = snapshot == nil; loaded = true; return }
        do {
            snapshot = try await APIClient.shared.get("/api/patients/me/connections", as: ConnectionsSnapshot.self)
            failed = false; error = nil
        } catch {
            failed = snapshot == nil
            self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription
        }
        loaded = true
    }

    /// Ends one desk device grant. The doctor loses access at once.
    func disconnect(_ d: DeskDevice, offline: Bool) async -> Bool {
        busy = true; defer { busy = false }
        do {
            try await APIClient.shared.fire("DELETE", "/api/patients/me/access-grants/\(d.grantId)", body: Optional<Empty>.none)
            await load(offline: offline)
            return true
        } catch {
            self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription
            return false
        }
    }

    var activeDevices: [DeskDevice] { snapshot?.deskDevices.filter(\.active) ?? [] }

    /// The Apple Health source the server holds, if any.
    var serverHealth: HealthSource? { snapshot?.healthSources.first { $0.source == "healthkit" } }

    /// The real last sync: the later of this phone's own record and the time the server recorded. Nil when neither exists.
    func lastSync(local: Date?) -> Date? {
        [local, serverHealth?.lastSyncedAt].compactMap { $0 }.max()
    }

    /// Connected only with a real sync in the last 7 days. Idle when it connected once and nothing is new.
    /// Not connected when Health was never connected. Unknown when the server could not be read and the phone has no record.
    func healthStatus(local: Date?, hasSamples: Bool) -> ConnectionStatus {
        let last = lastSync(local: local)
        if let last {
            return Date().timeIntervalSince(last) < 7 * 86400 ? .connected : .idle
        }
        if failed { return hasSamples ? .idle : .unknown }
        return hasSamples ? .idle : .notConnected
    }

    func deskStatus(_ d: DeskDevice) -> ConnectionStatus { d.active ? .connected : .notConnected }
}
