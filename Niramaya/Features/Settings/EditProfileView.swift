import SwiftUI

/// Edit what you gave at sign up. Name, age and gender are saved with Save; height and weight save on their own
/// a moment after you stop typing, and the BMI shown is the API's answer.
struct EditProfileView: View {
    @Environment(ProfileStore.self) private var store
    @Environment(Session.self) private var session
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ProfileDraft()
    @State private var seed: String?
    @State private var loaded = false

    var body: some View {
        ScreenScroll(spacing: 22) {
            KitPageTitle("profile.edit.title")
            VStack(alignment: .leading, spacing: 12) {
                KitSectionHead("profile.edit.picture")
                AvatarChooser(group: store.profile?.avatarGroup ?? "xa", seed: $seed)
            }
            VStack(alignment: .leading, spacing: 12) {
                KitSectionHead("profile.edit.about")
                AboutForm(draft: draft)
            }
            VStack(alignment: .leading, spacing: 12) {
                KitSectionHead("profile.edit.body")
                BodyForm(draft: draft, bmi: store.profile?.bmi)
            }
            if let b = draft.banner { Notice(verbatim: b, severity: .info) }
            BusyButton(key: "common.save", busy: draft.busy, id: "profile-save") { Task { await save() } }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = ProfileDraft(store.profile)
            seed = store.profile?.avatarSeed
        }
        .task(id: draft.heightText + "|" + draft.weightText) {
            guard loaded, Double(draft.heightText) != nil, Double(draft.weightText) != nil else { return }
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled, draft.heightText != ProfileDraft.fmt(store.profile?.heightCm ?? -1) || draft.weightText != ProfileDraft.fmt(store.profile?.weightKg ?? -1) { _ = await draft.saveBody(store) }
        }
    }

    private func save() async {
        let about = await draft.saveAbout(store, session: session)
        let body = await draft.saveBody(store)
        var pic = true
        if let seed, seed != store.profile?.avatarSeed {
            do { try await store.patch(ProfilePatch(avatarSeed: seed)) } catch { draft.banner = friendlyError(error); pic = false }
        }
        if about && body && pic { Haptic.success(); toasts.say(L.t("profile.saved")); dismiss() }
    }
}
