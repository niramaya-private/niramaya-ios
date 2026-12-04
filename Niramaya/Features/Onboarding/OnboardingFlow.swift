import SwiftUI

/// Sign up after the account exists: about you, body, your illustration, Apple Health, notifications, done.
/// One step per screen. The API says where to start (the first incomplete step), so a killed app resumes in place.
/// Apple Health and notifications can always be skipped.
struct OnboardingFlow: View {
    enum Step: Int { case about = 1, body, avatar, health, notifications, done }
    static let total = 7

    @Environment(ProfileStore.self) private var store
    @Environment(Session.self) private var session
    @State private var step: Step
    @State private var draft: ProfileDraft
    @State private var seed: String?
    @State private var forward = true

    init(profile: PatientProfile?) {
        let start: Step = switch profile?.onboarding.nextStep { case "body": .body; case "avatar": .avatar; case "health": .health; case "notifications": .notifications; case "finish": .done; default: .about }
        _step = State(initialValue: Launch.value("-onbstep").flatMap { Int($0) }.flatMap(Step.init) ?? start)
        let d = ProfileDraft(profile)
        if let f = Launch.draft, f.count == 5, profile?.name == nil { d.name = f[0]; d.ageText = f[1]; d.sex = f[2].isEmpty ? nil : f[2]; d.heightText = f[3]; d.weightText = f[4] }
        _draft = State(initialValue: d)
        _seed = State(initialValue: profile?.avatarSeed)
    }

    private var userId: String { session.user?.id ?? "" }

    var body: some View {
        ZStack {
            switch step {
            case .about: AboutStep(draft: draft, next: { go(.body) })
            case .body: BodyStep(draft: draft, back: { go(.about, back: true) }, next: { go(.avatar) })
            case .avatar: AvatarStep(seed: $seed, back: { go(.body, back: true) }, next: { go(.health) })
            case .health: HealthStep(back: { go(.avatar, back: true) }, next: { go(.notifications) })
            case .notifications: NotificationsStep(back: { go(.health, back: true) }, next: { go(.done) })
            case .done: DoneStep(seed: seed, back: { go(.notifications, back: true) })
            }
        }
        .id(step)
        .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
        .background(NirColor.background.ignoresSafeArea())
    }

    private func go(_ s: Step, back: Bool = false) {
        forward = !back
        withAnimation(.smooth(duration: 0.28)) { step = s }
    }
}

/// The shared page: back button and progress dots on top, a title, the content, and the buttons pinned below.
struct StepScaffold<Content: View, Footer: View>: View {
    let index: Int
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey?
    var onBack: (() -> Void)?
    /// The mascot beside the title: calm by default, concerned when the step shows a problem, happy on the last page.
    var mood: AuthMascot.Mood = .calm
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let onBack {
                    Button { onBack() } label: { Label("common.back", systemImage: "chevron.left") }
                        .buttonStyle(.kitQuiet).accessibilityIdentifier("back")
                } else { Color.clear.frame(width: 1, height: 44) }
                Spacer()
                StepDots(current: index, total: OnboardingFlow.total)
            }
            .padding(.horizontal, 24).padding(.top, 4)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(title)
                                .font(.display(34, relativeTo: .largeTitle)).tracking(-34 * 0.02)
                                .foregroundStyle(NirColor.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                            if let subtitle {
                                Text(subtitle).font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.dim2)
                                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                        AuthMascot(mood: mood, size: 30)
                    }
                    content
                }
                .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)

            VStack(spacing: 4) { footer }
                .padding(.horizontal, 24).padding(.bottom, 12).padding(.top, 8)
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
    }
}

/// Seven dots: the ones behind you are ink, this one is long, the ones ahead are outlines.
struct StepDots: View {
    let current: Int   // 0 based
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i <= current ? NirColor.ink : Color.clear)
                    .overlay(Capsule().strokeBorder(i <= current ? NirColor.ink : NirColor.line, lineWidth: 1))
                    .frame(width: i == current ? 22 : 8, height: 8)
            }
        }
        .animation(.smooth(duration: 0.25), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L.t("firstrun.step", current + 1, total)))
    }
}

/// A primary button that shows a spinner while it works.
struct BusyButton: View {
    let key: LocalizedStringKey
    let busy: Bool
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(NirColor.background) }
                Text(key)
            }.frame(maxWidth: .infinity)
        }
        .buttonStyle(.kit(.primary, fullWidth: true))
        .disabled(busy)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Steps

private struct AboutStep: View {
    let draft: ProfileDraft
    let next: () -> Void
    @Environment(ProfileStore.self) private var store
    @Environment(Session.self) private var session

    var body: some View {
        StepScaffold(index: 1, title: "onboarding.about.title", subtitle: "onboarding.about.sub", mood: draft.banner == nil ? .calm : .concerned) {
            AboutForm(draft: draft)
            if let b = draft.banner { Notice(verbatim: b, severity: .info) }
        } footer: {
            BusyButton(key: "login.continue", busy: draft.busy, id: "about-continue") {
                Task { if await draft.saveAbout(store, session: session) { next() } }
            }
        }
        .task { if Launch.auto("about") { try? await Task.sleep(for: .milliseconds(800)); if await draft.saveAbout(store, session: session) { next() } } }
    }
}

private struct BodyStep: View {
    let draft: ProfileDraft
    let back: () -> Void
    let next: () -> Void
    @Environment(ProfileStore.self) private var store

    var body: some View {
        StepScaffold(index: 2, title: "onboarding.body.title", subtitle: "onboarding.body.sub", onBack: back, mood: draft.banner == nil ? .calm : .concerned) {
            BodyForm(draft: draft, bmi: store.profile?.bmi)
            if let b = draft.banner { Notice(verbatim: b, severity: .info) }
        } footer: {
            BusyButton(key: "login.continue", busy: draft.busy, id: "body-continue") {
                Task { if await draft.saveBody(store) { next() } }
            }
        }
        .task { if Launch.auto("body") { try? await Task.sleep(for: .milliseconds(1500)); if await draft.saveBody(store) { next() } } }
        // The BMI is the API's number: once both figures are typed, a moment after the last key they are sent and the answer shown.
        .task(id: draft.heightText + "|" + draft.weightText) {
            guard Double(draft.heightText) != nil, Double(draft.weightText) != nil else { return }
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { _ = await draft.saveBody(store) }
        }
    }
}

private struct AvatarStep: View {
    @Binding var seed: String?
    let back: () -> Void
    let next: () -> Void
    @Environment(ProfileStore.self) private var store
    @State private var busy = false
    @State private var error: String?

    private var group: String { store.profile?.avatarGroup ?? "xa" }

    var body: some View {
        StepScaffold(index: 3, title: "onboarding.avatar.title", subtitle: "onboarding.avatar.sub", onBack: back, mood: error == nil ? .calm : .concerned) {
            AvatarChooser(group: group, seed: $seed)
            if let error { Notice(verbatim: error, severity: .info) }
        } footer: {
            BusyButton(key: "login.continue", busy: busy, id: "avatar-continue") { Task { await save() } }
        }
        .onAppear { if AvatarKey(seed)?.group != group { seed = AvatarKey(group: group, n: Int.random(in: 1...6)).seed } }
        .task { if Launch.auto("avatar") { try? await Task.sleep(for: .milliseconds(1200)); await save() } }
    }

    private func save() async {
        busy = true; error = nil; defer { busy = false }
        do { try await store.patch(ProfilePatch(avatarSeed: seed)); next() } catch { self.error = friendlyError(error) }
    }
}

private struct DoneStep: View {
    let seed: String?
    let back: () -> Void
    @Environment(ProfileStore.self) private var store
    @Environment(Session.self) private var session
    @State private var busy = false
    @State private var error: String?

    private var first: String { (store.profile?.name ?? "").split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        StepScaffold(index: 6, title: "onboarding.done.title", onBack: back, mood: error == nil ? .happy : .concerned) {
            VStack(spacing: 20) {
                if let key = AvatarKey(seed) {
                    ColorField(key.fill, padding: 20) {
                        Image(key.asset).resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 220)
                    }
                    .accessibilityHidden(true)
                }
                Text(first.isEmpty ? L.t("onboarding.done.line_plain") : L.t("onboarding.done.line", first))
                    .font(.ui(17, relativeTo: .body)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let error { Notice(verbatim: error, severity: .info) }
            }
        } footer: {
            BusyButton(key: "onboarding.done.cta", busy: busy, id: "done-go") { Task { await finish() } }
        }
        .task { if Launch.auto("done") { try? await Task.sleep(for: .milliseconds(1200)); await finish() } }
    }

    private func finish() async {
        busy = true; error = nil; defer { busy = false }
        do { try await store.mark("complete", userId: session.user?.id ?? ""); Haptic.success() } catch { self.error = friendlyError(error) }
    }
}
