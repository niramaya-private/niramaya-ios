import SwiftUI

enum MoreRoute: Hashable { case profile, language, health, safetyInfo, appointments, privacy, about }

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages
    @Environment(ProfileStore.self) private var profiles
    @AppStorage("lang") private var lang = "en"
    @AppStorage("remindersOn") private var reminders = false
    @State private var path: [MoreRoute] = {
        switch Launch.open { case "privacy": [.privacy]; case "health", "healthdenied": [.health]; case "safetyinfo": [.safetyInfo]; case "appointments": [.appointments]; case "settings": [.language]; case "editprofile": [.profile]; default: [] }
    }()
    @State private var confirmSignOut = false

    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }
    var body: some View {
        NavigationStack(path: $path) { content }
    }

    @ViewBuilder private var content: some View {
        ScreenScroll(spacing: KitLayout.sectionGap) {
            KitPageTitle("more.title").riseIn(index: 0)
            profile.riseIn(index: 1)
            section("more.your_info") {
                link(.appointments, "calendar", "more.appointments", id: "open-appointments")
                link(.safetyInfo, "cross.case", "more.safety_info", id: "open-safety-info")
                link(.privacy, "lock.shield", "more.privacy", id: "open-privacy")
            }.riseIn(index: 2)
            section("more.settings") {
                Button { path.append(.language) } label: { Row(icon: "globe", title: Text("settings.language")) { Text(verbatim: langName).font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2); Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-settings")
                Row(icon: "bell", title: Text("more.reminders")) {
                    Toggle("", isOn: Binding(get: { reminders }, set: { on in
                        reminders = on; Haptic.selection()
                        if on { Task { _ = await Reminders.ask(); await Reminders.schedule(doses.today) } }
                    })).labelsHidden().tint(NirColor.pine2).accessibilityLabel(Text("more.reminders"))
                }
                link(.health, "heart.text.square", "more.health", id: "open-health")
            }.riseIn(index: 3)
            section("more.account") {
                link(.about, "info.circle", "more.about", id: "open-about")
                Button { confirmSignOut = true } label: { Row(icon: "rectangle.portrait.and.arrow.right", title: Text("settings.signout")) }.buttonStyle(.plain).accessibilityIdentifier("signout")
            }.riseIn(index: 4)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: MoreRoute.self) { r in
            switch r {
            case .profile: EditProfileView()
            case .language: LanguageView()
            case .health: HealthStatusView()
            case .safetyInfo: SafetyInfoView()
            case .appointments: AppointmentsView()
            case .privacy: PrivacyView()
            case .about: AboutView()
            }
        }
        .confirmationDialog(Text("more.signout.confirm"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("settings.signout", role: .destructive) { Task { await session.signOut() } }
            Button("common.cancel", role: .cancel) {}
        }
    }
}

extension MoreView {
    private func section<C: View>(_ title: LocalizedStringKey, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: KitLayout.headGap) {
            KitSectionHead(title)
            RowGroup { rows() }
        }
    }

    private func link(_ r: MoreRoute, _ icon: String, _ title: LocalizedStringKey, id: String) -> some View {
        Button { path.append(r) } label: { Row(icon: icon, title: Text(title)) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    /// The one way into the profile: the picture, the name and who you are. Opens Edit profile.
    private var profile: some View {
        let p = profiles.profile
        let name = p?.name ?? session.user?.name ?? session.user?.identifier ?? ""
        return Button { path.append(.profile) } label: {
            KitPanel(padding: 14) {
                HStack(spacing: 14) {
                    AvatarView(seed: p?.avatarSeed, name: name, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: name).font(.ui(17, .uiStrong, relativeTo: .headline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        if let age = p?.age { Text(L.t("more.age", age)).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                        else if let id = session.user?.identifier { Text(verbatim: id).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    Chevron()
                }
            }
        }
        .buttonStyle(.kitPress).accessibilityIdentifier("open-profile")
    }
}

struct LanguageView: View {
    @Environment(Session.self) private var session
    @AppStorage("lang") private var lang = "en"
    private let english: [String: String] = ["en": "English", "hi": "Hindi", "ml": "Malayalam", "ta": "Tamil", "te": "Telugu", "kn": "Kannada", "bn": "Bengali", "mr": "Marathi"]
    var body: some View {
        ScreenScroll(spacing: 16) {
            KitPageTitle("settings.language")
            RowGroup {
                ForEach(Config.languages, id: \.code) { l in
                    Button { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } label: {
                        Row(title: Text(verbatim: l.name), subtitle: Text(verbatim: english[l.code] ?? "")) {
                            Image(systemName: lang == l.code ? "largecircle.fill.circle" : "circle").foregroundStyle(lang == l.code ? NirColor.ink : NirColor.dim2)
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(lang == l.code ? .isSelected : []).accessibilityIdentifier("lang-\(l.code)")
                }
            }
            Notice("settings.translation_note", severity: .info)
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}

struct AboutView: View {
    var body: some View {
        ScreenScroll(spacing: 16) {
            KitPageTitle("more.about")
            Card {
                Text("app.disclaimer").font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                Text("app.synthetic").font(.ui(15)).foregroundStyle(NirColor.dim2)
            }
            Card {
                Text(L.t("settings.version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")).font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                Text(L.t("settings.server", Config.baseURL.absoluteString)).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
