import SwiftUI

/// Apple Health. Says what is read, asks only when the person taps Connect, and "Not now" always works.
struct HealthStep: View {
    let back: () -> Void
    let next: () -> Void
    @Environment(AppState.self) private var app
    @Environment(ProfileStore.self) private var store
    @Environment(Session.self) private var session
    @State private var busy = false
    @State private var error: String?
    @State private var offer: (heightCm: Double?, weightKg: Double?)?

    var body: some View {
        StepScaffold(index: 4, title: "onboarding.health.title", onBack: back) {
            if let offer { prefill(offer) } else {
                RowGroup { ForEach(HType.allCases) { t in Row(icon: t.icon, title: Text(LocalizedStringKey(t.nameKey))) } }
                Text("onboarding.health.note").font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            }
            if let error { Notice(verbatim: error, severity: .info) }
        } footer: {
            if offer != nil {
                BusyButton(key: "login.continue", busy: busy, id: "health-continue") { Task { await advance() } }
            } else {
                BusyButton(key: "health.connect", busy: busy, id: "health-connect") { Task { await connect() } }
                Button { Task { await advance() } } label: { Text("firstrun.not_now") }
                    .buttonStyle(.kitQuiet).disabled(busy).accessibilityIdentifier("health-notnow")
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(1200))
            if Launch.auto("health-connect") { await connect() } else if Launch.auto("health-notnow") { await advance() }
        }
    }

    @ViewBuilder private func prefill(_ o: (heightCm: Double?, weightKg: Double?)) -> some View {
        KitPanel {
            VStack(alignment: .leading, spacing: 2) {
                Text("onboarding.health.prefill").font(.ui(16, .uiStrong, relativeTo: .body)).foregroundStyle(NirColor.ink).padding(.bottom, 8)
                if let h = o.heightCm { Row(icon: "ruler", title: Text(L.t("onboarding.health.height_is", ProfileDraft.fmt(h)))) }
                if let w = o.weightKg { Row(icon: "scalemass", title: Text(L.t("onboarding.health.weight_is", ProfileDraft.fmt(w)))) }
                Button { Task { await usePrefill(o) } } label: { Text("onboarding.health.use").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.secondary, fullWidth: true)).disabled(busy).accessibilityIdentifier("health-use").padding(.top, 8)
            }
        }
    }

    private func connect() async {
        busy = true; error = nil; defer { busy = false }
        do { try await HealthSyncCenter.shared.requestAccess() } catch { self.error = L.t("health.unavailable"); return }
        Task { await HealthSyncCenter.shared.syncOnOpen(app, force: true) }
        let body = await HealthSyncCenter.shared.latestBody()
        let p = store.profile
        let differs = (body.heightCm.map { abs($0 - (p?.heightCm ?? 0)) > 0.5 } ?? false) || (body.weightKg.map { abs($0 - (p?.weightKg ?? 0)) > 0.1 } ?? false)
        if differs { offer = body; return }
        await advance(skipBusy: true)
    }

    private func usePrefill(_ o: (heightCm: Double?, weightKg: Double?)) async {
        busy = true; defer { busy = false }
        if let h = o.heightCm { try? await store.patch(ProfilePatch(heightCm: h.rounded())) }
        if let w = o.weightKg { try? await store.patch(ProfilePatch(weightKg: (w * 2).rounded() / 2)) }
        await advance(skipBusy: true)
    }

    /// Records that this step was shown (connected or not) so a restart does not ask again.
    private func advance(skipBusy: Bool = false) async {
        if !skipBusy { busy = true }
        defer { if !skipBusy { busy = false } }
        do { try await store.mark("health", userId: session.user?.id ?? ""); next() } catch { self.error = friendlyError(error) }
    }
}

/// Notifications: medicine reminders and messages from the clinic. The phone's own prompt appears only on Allow.
struct NotificationsStep: View {
    let back: () -> Void
    let next: () -> Void
    @Environment(ProfileStore.self) private var store
    @Environment(Session.self) private var session
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        StepScaffold(index: 5, title: "onboarding.notify.title", onBack: back) {
            RowGroup {
                Row(icon: "pills", title: Text("onboarding.notify.a"))
                Row(icon: "envelope", title: Text("onboarding.notify.b"))
            }
            if let error { Notice(verbatim: error, severity: .info) }
        } footer: {
            BusyButton(key: "onboarding.notify.allow", busy: busy, id: "notify-allow") { Task { await decide(allow: true) } }
            Button { Task { await decide(allow: false) } } label: { Text("firstrun.not_now") }
                .buttonStyle(.kitQuiet).disabled(busy).accessibilityIdentifier("notify-notnow")
        }
        .task {
            try? await Task.sleep(for: .milliseconds(1200))
            if Launch.auto("notify-allow") { await decide(allow: true) } else if Launch.auto("notify-notnow") { await decide(allow: false) }
        }
    }

    private func decide(allow: Bool) async {
        busy = true; error = nil; defer { busy = false }
        var on = false
        if allow { on = await Reminders.ask() }
        UserDefaults.standard.set(on, forKey: "remindersOn")
        do { try await store.mark("notifications", userId: session.user?.id ?? ""); next() } catch { self.error = friendlyError(error) }
    }
}
