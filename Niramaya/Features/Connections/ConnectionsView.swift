import SwiftUI

/// Words for what a desk device sent or did. An unknown kind is shown as the API gave it.
private func flowText(_ f: DataFlow) -> String {
    let key = "connection.flow." + f.kind
    let name = L.t(key)
    return "\(name == key ? f.kind : name) \(f.count.formatted(.number.locale(L.locale)))"
}

private func scopeText(_ scopes: [String]) -> String? {
    scopes.isEmpty ? nil : sentenceCase(scopes.map { L.t("scope.\($0)") }.joined(separator: ", "))
}

/// Which clinic desk devices are connected to me and what Apple Health has sent. Every value is the API's or HealthKit's.
struct ConnectionsView: View {
    @Environment(AppState.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @State private var store = ConnectionsStore()
    @State private var hc = HealthSyncCenter.shared
    @State private var confirm: DeskDevice?

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("connection.title")
            if let e = store.error, store.loaded { Notice(verbatim: e, severity: .info) { Task { await load() } } }
            if !store.loaded { SkeletonList(rows: 2) } else {
                desk
                health
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await load(); await hc.loadStatus() }
        .refreshable { await load() }
        .confirmationDialog(Text("connection.disconnect.confirm"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button("connection.disconnect", role: .destructive) {
                if let d = confirm { Task { if await store.disconnect(d, offline: app.offline) { Haptic.success(); toasts.say(L.t("share.revoked")) } } }
            }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func load() async { await store.load(offline: app.offline) }

    // MARK: desk devices

    @ViewBuilder private var desk: some View {
        NirGroup(header: "connection.desk_group") {
            let devices = store.snapshot?.deskDevices ?? []
            if devices.isEmpty {
                ConnectionRow(icon: "display", name: L.t("connection.desk_empty"), status: store.failed ? .unknown : .notConnected)
            } else {
                ForEach(devices) { d in
                    VStack(alignment: .leading, spacing: 0) {
                        ConnectionRow(icon: "display", name: d.deviceName, status: store.deskStatus(d), facts: facts(d))
                        if d.active {
                            Button(role: .destructive) { confirm = d } label: { Text("connection.disconnect").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                                .buttonStyle(.plain).foregroundStyle(NirColor.alert).padding(.leading, 40).padding(.bottom, 8)
                                .disabled(store.busy).accessibilityIdentifier("disconnect-\(d.deviceName)")
                        }
                    }
                }
            }
        }
    }

    private func facts(_ d: DeskDevice) -> [ConnectionFact] {
        var f = [
            ConnectionFact("connection.doctor", d.doctorName),
            ConnectionFact("connection.since", date: d.connectedSince),
            ConnectionFact("connection.last_activity", date: d.lastActivityAt),
            ConnectionFact("connection.scopes", scopeText(d.scopes)),
        ]
        if let ended = d.endedAt { f.append(ConnectionFact("connection.ended", date: ended)) }
        else { f.append(ConnectionFact("connection.expires", date: d.grantExpiresAt)) }
        f.append(ConnectionFact("connection.flowing", d.dataFlowing.isEmpty ? nil : d.dataFlowing.map(flowText).joined(separator: ", ")))
        return f
    }

    // MARK: Apple Health

    @ViewBuilder private var health: some View {
        let server = store.serverHealth
        let local = app.lastHealthSync
        let status = store.healthStatus(local: local, hasSamples: !hc.lastSample.isEmpty)
        NirGroup(header: "connection.health") {
            ConnectionRow(icon: "heart.text.square", name: L.t("health.source.apple"),
                          status: status,
                          facts: status == .notConnected ? [] : [
                            ConnectionFact("connection.last_sync", date: store.lastSync(local: local)),
                            ConnectionFact("connection.last_sample", date: server?.lastSampleAt ?? hc.lastSample.values.max()),
                            ConnectionFact("connection.samples", server.map { $0.samples.formatted(.number.locale(L.locale)) }),
                            ConnectionFact("connection.synced", syncedTypes(server)),
                          ])
        }
    }

    private func syncedTypes(_ s: HealthSource?) -> String? {
        guard let s else { return nil }
        let names = s.types.filter { $0.readings7d > 0 }.map { L.t("vital." + $0.type) }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }
}

/// The compact line on Today: the overall state of what is connected, one row, opens the Connections screen.
struct ConnectionsSummaryRow: View {
    let store: ConnectionsStore
    let healthStatus: ConnectionStatus
    let action: () -> Void

    private var overall: ConnectionStatus {
        if !store.activeDevices.isEmpty || healthStatus == .connected { return .connected }
        if healthStatus == .idle { return .idle }
        return store.failed ? .unknown : .notConnected
    }

    private var names: String? {
        var n = store.activeDevices.map(\.deviceName)
        if healthStatus == .connected || healthStatus == .idle { n.append(L.t("health.source.apple")) }
        return n.isEmpty ? nil : n.joined(separator: ", ")
    }

    var body: some View {
        Button { Haptic.selection(); action() } label: {
            ListRow(title: Text("connection.title"), subtitle: names.map { Text(verbatim: $0) },
                    leading: { IconDisc(symbol: "link") }, trailing: { ConnectionPill(status: overall); Chevron() })
        }
        .buttonStyle(.plain).accessibilityIdentifier("open-connections")
    }
}
