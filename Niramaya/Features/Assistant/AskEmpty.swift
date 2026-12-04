import SwiftUI

/// What the patient's record has, so the suggestions are about their own data. Counts only, nothing is stored.
@Observable @MainActor
final class AskContext {
    var meds = false
    var appointments = false
    var labs = false
    var visits = false
    var loaded = false

    func load() async {
        guard !loaded else { return }
        #if DEBUG
        if Launch.has("-askdemo") { meds = true; appointments = true; labs = true; visits = true; loaded = true; return }
        #endif
        async let m: [Empty]? = try? await APIClient.shared.get("/api/patients/me/medications")
        async let a: [Empty]? = try? await APIClient.shared.get("/api/appointments/mine")
        async let l: [Empty]? = try? await APIClient.shared.get("/api/patients/me/labs")
        async let v: [Empty]? = try? await APIClient.shared.get("/api/patients/me/visit-summaries")
        let r = await (m, a, l, v)
        meds = !(r.0 ?? []).isEmpty; appointments = !(r.1 ?? []).isEmpty; labs = !(r.2 ?? []).isEmpty; visits = !(r.3 ?? []).isEmpty
        loaded = true
    }

    struct Group: Identifiable { let id: String; let title: String; let items: [(icon: String, key: String)] }

    /// Groups with something to ask about. With nothing in the record yet, the generic questions stay.
    var groups: [Group] {
        var g: [Group] = []
        if meds || !loaded { g.append(Group(id: "meds", title: "ask.group.medicines", items: [("pills.fill", "ask.sug.meds_today"), ("fork.knife", "ask.sug.food")])) }
        if appointments || !loaded { g.append(Group(id: "appt", title: "ask.group.appointments", items: [("calendar", "ask.sug.next_appt")])) }
        var results: [(icon: String, key: String)] = []
        if labs || !loaded { results.append(("testtube.2", "ask.sug.last_lab")) }
        if visits || !loaded { results.append(("stethoscope", "ask.sug.last_visit")) }
        if !results.isEmpty { g.append(Group(id: "results", title: "ask.group.results", items: results)) }
        if g.isEmpty { g = [Group(id: "meds", title: "ask.group.medicines", items: [("pills.fill", "ask.sug.meds_today")])] }
        return g
    }
}

/// The first thing you see: the mascot, a greeting, and questions drawn from your own record.
struct AskEmpty: View {
    let name: String?
    let offline: Bool
    let state: OrbState
    let context: AskContext
    var send: (String) -> Void
    var voice: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var engine = NirmayaMascotEngine()
    @State private var floating = false

    var body: some View {
        VStack(spacing: 0) {
            NirmayaMascotView(size: 120, engine: engine) { OrbSignal(state: offline ? .idle : state) }
                .frame(width: 140, height: 170)
                .offset(y: floating ? -5 : 5)
                .animation(reduce ? nil : .easeInOut(duration: 2.6).repeatForever(autoreverses: true), value: floating)
                .onAppear { if !reduce { floating = true } }
                .accessibilityHidden(true)
            Group {
                if let name, !name.isEmpty { Text(verbatim: L.t("ask.greeting", name)) } else { Text("ask.greeting.noname") }
            }
            .font(.display(30, relativeTo: .title)).tracking(-30 * 0.03).foregroundStyle(NirColor.ink).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 4).accessibilityAddTraits(.isHeader)
            Text(offline ? "ask.offline.body" : "ask.greeting.sub").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 8).padding(.horizontal, 12)
            if !offline {
                Button { voice() } label: { Label("ask.voicemode.open", systemImage: "waveform") }
                    .buttonStyle(.kit(.mint, compact: true)).padding(.top, 16).accessibilityIdentifier("ask-voice-mode")
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(context.groups) { g in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(LocalizedStringKey(g.title)).font(.ui(12, .uiStrong, relativeTo: .caption)).textCase(.uppercase).tracking(0.8).foregroundStyle(NirColor.dim2)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                ForEach(g.items, id: \.key) { item in card(item.icon, item.key) }
                            }
                        }
                    }
                }
                .padding(.top, 28)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func card(_ icon: String, _ key: String) -> some View {
        Button { send(L.t(key)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(NirColor.pine)
                    .frame(width: 32, height: 32).background(NirColor.wash, in: Circle())
                Text(LocalizedStringKey(key)).font(.ui(14.5, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.sm + 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NirRadius.sm + 4, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
        }
        .buttonStyle(.kitPress)
        .accessibilityIdentifier("sug-\(key)")
    }
}
