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

    /// Questions about what the record actually holds, at most three. An empty record gives none, and nothing shows before it has loaded.
    var suggestions: [(icon: String, key: String)] {
        guard loaded else { return [] }
        var r: [(icon: String, key: String)] = []
        if meds { r.append(("clock", "ask.sug.next_dose")); r.append(("pills", "ask.sug.meds_now")) }
        if appointments { r.append(("calendar", "ask.sug.next_appt")) }
        if labs { r.append(("testtube.2", "ask.sug.last_lab")) }
        if visits { r.append(("stethoscope", "ask.sug.last_visit")) }
        return Array(r.prefix(4))
    }
}

/// The first thing you see: a greeting line and questions drawn from your own record. No illustration.
struct AskEmpty: View {
    let name: String?
    let offline: Bool
    let context: AskContext
    var send: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            NirmayaAvatar(size: 64).accessibilityHidden(true)
            Group {
                if let name, !name.isEmpty { Text(verbatim: L.t("ask.greeting", name)) } else { Text("ask.greeting.noname") }
            }
            .font(.ui(28, .uiStrong, relativeTo: .title)).tracking(-0.4).foregroundStyle(NirColor.ink)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if offline {
                Notice("ask.offline.body", severity: .info)
            } else if !context.suggestions.isEmpty {
                NirGroup(header: "ask.try") {
                    ForEach(context.suggestions, id: \.key) { item in row(item.icon, item.key) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 28)
    }

    private func row(_ icon: String, _ key: String) -> some View {
        Button { send(L.t(key)) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .regular)).foregroundStyle(NirColor.dim2).frame(width: 24).accessibilityHidden(true)
                Text(LocalizedStringKey(key)).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Chevron()
            }
            .padding(.vertical, 10).frame(minHeight: 52, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sug-\(key)")
    }
}
