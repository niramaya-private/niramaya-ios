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

    private var key: AvatarKey { AvatarKey(seed ?? store.profile?.avatarSeed) ?? AvatarKey(group: store.profile?.avatarGroup ?? "xa", n: 1) }
    private var options: [AvatarKey] { (1...6).map { AvatarKey(group: store.profile?.avatarGroup ?? "xa", n: $0) } }

    var body: some View {
        ScreenScroll(spacing: 22) {
            PageHeader("profile.edit.title", subtitle: "profile.edit.sub", icon: "person.crop.circle")
            avatarCard.nirEntrance(1)
            formCard("profile.edit.about", index: 2) { AboutForm(draft: draft) }
            formCard("profile.edit.body", index: 3) { BodyForm(draft: draft, bmi: store.profile?.bmi) }
            if let b = draft.banner { Notice(verbatim: b, severity: .info) }
        }
        .pageStickyAction("common.save", enabled: !draft.name.trimmingCharacters(in: .whitespaces).isEmpty, busy: draft.busy, id: "profile-save") { Task { await save() } }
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

    private func formCard<C: View>(_ title: LocalizedStringKey, index: Int, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title)
            content().padding(KitLayout.panelPadding).frame(maxWidth: .infinity, alignment: .leading).nirLayered()
        }.nirEntrance(index)
    }

    /// The picture: a big round avatar and six small ones to choose from, as chips.
    private var avatarCard: some View {
        VStack(spacing: 16) {
            Image(key.asset).resizable().scaledToFit().padding(8).frame(width: 128, height: 128)
                .background(key.fill, in: Circle()).clipShape(Circle())
                .overlay(Circle().strokeBorder(NirColor.accent, lineWidth: 3))
                .id(key.asset).transition(.scale(scale: 0.9).combined(with: .opacity))
                .accessibilityIdentifier("avatar-big").accessibilityLabel(Text("onboarding.illustration.a11y"))
            HStack(spacing: 8) {
                ForEach(options, id: \.n) { k in
                    let on = k == key
                    Button { Haptic.selection(); withAnimation(.nirSpring(duration: 0.3, bounce: 0.3)) { seed = k.seed } } label: {
                        Image(k.asset).resizable().scaledToFit().padding(2).background(k.fill, in: Circle()).clipShape(Circle())
                            .overlay(Circle().strokeBorder(on ? NirColor.accent : NirColor.rule, lineWidth: on ? 2.5 : 1))
                            .scaleEffect(on ? 1.08 : 1).frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                    }
                    .buttonStyle(.kitPress).accessibilityLabel(Text(L.t("onboarding.illustration.option", k.n))).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(KitLayout.panelPadding).frame(maxWidth: .infinity).nirLayered()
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
