import SwiftUI

enum MoreRoute: Hashable { case profile, language, health, safetyInfo, privacy, about, emergencyCard, caregivers, caring }

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages
    @Environment(ProfileStore.self) private var profiles
    @Environment(CaregiverStore.self) private var caregivers
    @AppStorage("lang") private var lang = "en"
    @AppStorage("remindersOn") private var reminders = false
    @State private var path: [MoreRoute] = {
        switch Launch.open { case "privacy": [.privacy]; case "health", "healthdenied": [.health]; case "safetyinfo": [.safetyInfo]; case "settings": [.language]; case "editprofile": [.profile]; case "about": [.about]; case "emergencycard": [.emergencyCard]; case "caregivers": [.caregivers]; default: [] }
    }()
    @State private var confirmSignOut = false

    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }
    var body: some View {
        NavigationStack(path: $path) { content }
    }

    @ViewBuilder private var content: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("more.title", subtitle: "more.sub", icon: "ellipsis.circle")
            profile
            NirGroup(header: "more.group_health") {
                link(.health, "heart.text.square", "more.health", id: "open-health")
                link(.safetyInfo, "cross.case", "more.safety_info", id: "open-safety-info")
                link(.emergencyCard, "staroflife", "ec.title", id: "open-emergency-card")
            }
            NirGroup(header: "more.group_sharing") {
                Button { app.showShare = true } label: { ListRow(icon: "qrcode", title: Text("more.qr")) }.buttonStyle(.plain).accessibilityIdentifier("open-qr")
                link(.privacy, "lock.shield", "more.privacy", id: "open-privacy")
                link(.caregivers, "person.2", "cg.title", id: "open-caregivers")
            }
            NirGroup(header: "more.account") {
                Button { path.append(.language) } label: { ListRow(icon: "globe", title: Text("settings.language")) { Text(verbatim: langName).font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2); Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-settings")
                ListRow(icon: "bell", title: Text("more.reminders")) {
                    Toggle("", isOn: Binding(get: { reminders }, set: { on in
                        reminders = on; Haptic.selection()
                        if on { Task { _ = await Reminders.ask(); await Reminders.schedule(doses.today) } }
                    })).labelsHidden().tint(NirColor.accent).accessibilityLabel(Text("more.reminders"))
                }
                link(.about, "info.circle", "more.about", id: "open-about")
            }
            Button { confirmSignOut = true } label: { Label("settings.signout", systemImage: "rectangle.portrait.and.arrow.right").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityIdentifier("signout")
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { if !app.offline { await caregivers.loadCaring() } }
        .navigationDestination(for: MoreRoute.self) { r in
            switch r {
            case .profile: EditProfileView()
            case .language: LanguageView()
            case .health: HealthStatusView()
            case .safetyInfo: SafetyInfoView()
            case .privacy: PrivacyView()
            case .about: AboutView()
            case .emergencyCard: EmergencyCardView()
            case .caregivers: CaregiversView()
            case .caring: CaregiverHomeView()
            }
        }
        .confirmationDialog(Text("more.signout.confirm"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("settings.signout", role: .destructive) { Task { await session.signOut() } }
            Button("common.cancel", role: .cancel) {}
        }
    }
}

extension MoreView {
    private func link(_ r: MoreRoute, _ icon: String, _ title: LocalizedStringKey, id: String) -> some View {
        Button { path.append(r) } label: { ListRow(icon: icon, title: Text(title)) }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    /// The one way into the profile: the picture, the name and who you are. Opens Edit profile.
    private var profile: some View {
        let p = profiles.profile
        let name = p?.name ?? session.user?.name ?? session.user?.identifier ?? ""
        return Button { path.append(.profile) } label: {
            NirGroup {
                HStack(spacing: 14) {
                    AvatarView(seed: p?.avatarSeed, name: name, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name).font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        if let age = p?.age { Text(L.t("more.age", age)).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                        else if let id = session.user?.identifier, id != name { Text(verbatim: id).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    Chevron()
                }
                .padding(.vertical, 12).frame(minHeight: 72).contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain).accessibilityIdentifier("open-profile")
    }
}

struct LanguageView: View {
    @Environment(Session.self) private var session
    @Environment(ProfileStore.self) private var profiles
    @AppStorage("lang") private var lang = "en"
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let english: [String: String] = ["en": "English", "hi": "Hindi", "ml": "Malayalam", "ta": "Tamil", "te": "Telugu", "kn": "Kannada", "bn": "Bengali", "mr": "Marathi"]
    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("settings.language", subtitle: "language.sub", icon: "globe")
            // The live preview: this line is already in the language you just picked.
            NirCard(tint: NirColor.mintSoft) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("language.preview").font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.6).textCase(.uppercase).foregroundStyle(NirColor.dim2)
                    Text(verbatim: L.t("today.greet.morning", (profiles.profile?.name ?? session.user?.name ?? "").split(separator: " ").first.map(String.init) ?? "")).font(.display(24, relativeTo: .title2)).foregroundStyle(NirColor.ink)
                        .contentTransition(.opacity).fixedSize(horizontal: false, vertical: true)
                }
            }.nirEntrance(1)
            PageSection(index: 2) {
                ForEach(Config.languages, id: \.code) { l in
                    let on = lang == l.code
                    Button { Haptic.selection(); withAnimation(reduce ? nil : .smooth(duration: 0.25)) { lang = l.code }; Task { await session.setLanguage(l.code) } } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: l.name).font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).lineLimit(2)
                                Text(verbatim: english[l.code] ?? "").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                            }
                            Spacer(minLength: 8)
                            ZStack {
                                Circle().strokeBorder(on ? Color.clear : NirColor.line, lineWidth: 1.5).background(Circle().fill(on ? NirColor.accent : Color.clear))
                                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(NirColor.onAccent).transition(.scale.combined(with: .opacity)) }
                            }.frame(width: 26, height: 26)
                        }
                        .padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
                    }
                    .buttonStyle(.kitPress).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("lang-\(l.code)")
                }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}

/// The app's mark and version, and the one place the standing note lives.
struct AboutView: View {
    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            PageHeader("more.about", subtitle: "about.sub", icon: "info.circle")
            NirHero {
                HStack(spacing: 16) {
                    Image(systemName: "cross.case.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(NirColor.stage)
                        .frame(width: 64, height: 64).background(NirColor.glow, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "Niramaya").font(.display(28, relativeTo: .title)).foregroundStyle(NirColor.stageInk)
                        Text(verbatim: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "").font(.nir(.mono, size: 15, relativeTo: .subheadline)).foregroundStyle(NirColor.stageDim)
                    }
                    Spacer(minLength: 0)
                }
            }.nirEntrance(1)
            PageSection(index: 2) {
                FactRow(label: "settings.version_label", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, mono: true)
                FactRow(label: "about.build", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String, mono: true)
                #if DEBUG
                FactRow(label: "settings.server_label", value: Config.baseURL.absoluteString, mono: true)
                #endif
            }
            Text("app.disclaimer.short").font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).frame(maxWidth: .infinity, alignment: .center).multilineTextAlignment(.center).nirEntrance(3)
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
