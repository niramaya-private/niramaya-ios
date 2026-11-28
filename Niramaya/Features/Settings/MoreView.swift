import SwiftUI

enum MoreRoute: Hashable { case profile, language, health, connections, safetyInfo, privacy, about, emergencyCard, caregivers, caring }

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
        switch Launch.open { case "privacy": [.privacy]; case "health", "healthdenied": [.health]; case "moreconnections": [.connections]; case "safetyinfo": [.safetyInfo]; case "settings": [.language]; case "editprofile": [.profile]; case "about": [.about]; case "emergencycard": [.emergencyCard]; case "caregivers": [.caregivers]; default: [] }
    }()
    @State private var confirmSignOut = false

    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }
    var body: some View {
        NavigationStack(path: $path) { content }
    }

    @ViewBuilder private var content: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("more.title")
            profile
            NirGroup(header: "more.account") {
                link(.profile, "person", "more.edit_profile", id: "open-edit-profile")
                Button { path.append(.language) } label: { ListRow(icon: "globe", title: Text("settings.language")) { Text(verbatim: langName).font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2); Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-settings")
            }
            NirGroup(header: "more.health_data") {
                link(.connections, "link", "connection.title", id: "open-connections")
                link(.health, "heart.text.square", "more.health", id: "open-health")
                link(.safetyInfo, "cross.case", "more.safety_info", id: "open-safety-info")
                ListRow(icon: "bell", title: Text("more.reminders")) {
                    Toggle("", isOn: Binding(get: { reminders }, set: { on in
                        reminders = on; Haptic.selection()
                        if on { Task { _ = await Reminders.ask(); await Reminders.schedule(doses.today) } }
                    })).labelsHidden().tint(NirColor.accent).accessibilityLabel(Text("more.reminders"))
                }
            }
            NirGroup(header: "more.privacy_access") {
                Button { app.showShare = true } label: { ListRow(icon: "qrcode", title: Text("more.qr")) }.buttonStyle(.plain).accessibilityIdentifier("open-qr")
                link(.emergencyCard, "staroflife", "ec.title", id: "open-emergency-card")
                link(.caregivers, "person.2", "cg.title", id: "open-caregivers")
                if caregivers.isCaregiver {
                    Button { path.append(.caring) } label: { ListRow(icon: "person.crop.circle.badge.checkmark", title: Text("cg.looking_after"), unread: !caregivers.invites.isEmpty) }.buttonStyle(.plain).accessibilityIdentifier("open-caring")
                }
                link(.privacy, "lock.shield", "more.privacy", id: "open-privacy")
            }
            NirGroup {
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
            case .connections: ConnectionsView()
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
    @AppStorage("lang") private var lang = "en"
    private let english: [String: String] = ["en": "English", "hi": "Hindi", "ml": "Malayalam", "ta": "Tamil", "te": "Telugu", "kn": "Kannada", "bn": "Bengali", "mr": "Marathi"]
    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("settings.language")
            NirGroup {
                ForEach(Config.languages, id: \.code) { l in
                    Button { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } label: {
                        Row(title: Text(verbatim: l.name), subtitle: Text(verbatim: english[l.code] ?? "")) {
                            Image(systemName: lang == l.code ? "checkmark" : "circle").font(.system(size: 14, weight: .semibold)).foregroundStyle(lang == l.code ? NirColor.accent : NirColor.line)
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(lang == l.code ? .isSelected : []).accessibilityIdentifier("lang-\(l.code)")
                }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}

/// The app's version and nothing else.
struct AboutView: View {
    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("more.about")
            NirGroup {
                FactRow(label: "settings.version_label", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, mono: true)
                #if DEBUG
                FactRow(label: "settings.server_label", value: Config.baseURL.absoluteString, mono: true)
                #endif
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
