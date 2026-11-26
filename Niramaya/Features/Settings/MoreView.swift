import SwiftUI

enum MoreRoute: Hashable { case profile, language, health, safetyInfo, appointments, privacy, about, messages }

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages
    @Environment(ProfileStore.self) private var profiles
    @AppStorage("lang") private var lang = "en"
    @AppStorage("remindersOn") private var reminders = false
    @State private var path: [MoreRoute] = {
        switch Launch.open { case "privacy": [.privacy]; case "health", "healthdenied": [.health]; case "safetyinfo": [.safetyInfo]; case "appointments": [.appointments]; case "settings": [.language]; case "editprofile": [.profile]; case "messages", "messagedetail": [.messages]; default: [] }
    }()
    @State private var confirmSignOut = false

    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }
    var body: some View {
        NavigationStack(path: $path) { content }
    }

    @ViewBuilder private var content: some View {
        ScreenScroll(spacing: KitLayout.stackGap) {
            KitPageTitle("more.title", meta: session.user?.identifier)
                .padding(.top, KitLayout.titleTop)
                .padding(.bottom, KitLayout.titleGap - KitLayout.stackGap)
                .riseIn(index: 0)
            profile.riseIn(index: 1)
            SettingsGroup(fill: NirColor.blue, title: "more.settings", line: "more.settings.line", glyph: "slider.horizontal.3") {
                Button { path.append(.language) } label: { Row(icon: "globe", title: Text("settings.language")) { Text(verbatim: langName).font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2); Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-settings")
                KitHairline()
                Row(icon: "bell", title: Text("more.reminders")) {
                    Toggle("", isOn: Binding(get: { reminders }, set: { on in
                        reminders = on; Haptic.selection()
                        if on { Task { _ = await Reminders.ask(); await Reminders.schedule(doses.today) } }
                    })).labelsHidden().tint(NirColor.green).accessibilityLabel(Text("more.reminders"))
                }
                KitHairline()
                Button { path.append(.health) } label: { Row(icon: "heart.text.square", title: Text("more.health")) { Chevron() } }.buttonStyle(.plain)
            }
            .riseIn(index: 2)
            SettingsGroup(fill: NirColor.pink, title: "more.your_info", line: "more.your_info.line", glyph: "person.text.rectangle") {
                Button { path.append(.messages) } label: {
                    Row(icon: "envelope", title: Text("more.messages")) {
                        if messages.unread > 0 { Text(verbatim: "\(messages.unread)").font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.onField).padding(.horizontal, 8).frame(minWidth: 24, minHeight: 24).background(NirColor.blue, in: Capsule()).accessibilityLabel(Text(L.t("messages.unread_count", messages.unread))) }
                        Chevron()
                    }
                }.buttonStyle(.plain).accessibilityIdentifier("open-messages")
                KitHairline()
                Button { path.append(.safetyInfo) } label: { Row(icon: "cross.case", title: Text("more.safety_info")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-safety-info")
                KitHairline()
                Button { path.append(.appointments) } label: { Row(icon: "calendar", title: Text("more.appointments")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-appointments")
                KitHairline()
                Button { app.showShare = true } label: { Row(icon: "qrcode", title: Text("more.qr")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-qr")
                KitHairline()
                Button { path.append(.privacy) } label: { Row(icon: "lock.shield", title: Text("more.privacy")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-privacy")
            }
            .riseIn(index: 3)
            SettingsGroup(fill: nil, title: "more.account", line: "more.account.line", glyph: "person.crop.circle") {
                Button { path.append(.about) } label: { Row(icon: "info.circle", title: Text("more.about")) { Chevron() } }.buttonStyle(.plain)
                KitHairline()
                Button { confirmSignOut = true } label: {
                    Row(icon: "rectangle.portrait.and.arrow.right", title: Text("settings.signout"))
                }.buttonStyle(.plain).accessibilityIdentifier("signout")
            }
            .riseIn(index: 4)
        }
        .navigationTitle("tab.more")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) } }
        .navigationDestination(for: MoreRoute.self) { r in
            switch r {
            case .profile: EditProfileView()
            case .language: LanguageView()
            case .health: HealthStatusView()
            case .safetyInfo: SafetyInfoView()
            case .appointments: AppointmentsView()
            case .privacy: PrivacyView()
            case .about: AboutView()
            case .messages: MessagesView()
            }
        }
        .onChange(of: app.openMessages, initial: true) { _, go in
            guard go else { return }
            app.openMessages = false
            if path.last != .messages { path.append(.messages) }
        }
        .confirmationDialog(Text("more.signout.confirm"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("settings.signout", role: .destructive) { Task { await session.signOut() } }
            Button("common.cancel", role: .cancel) {}
        }
    }
}

/// A settings group: a coloured band with a disc, a display title and a line, over a panel of rows. A group
/// with no fill is a plain panel with a hairline under its header.
struct SettingsGroup<Content: View>: View {
    let fill: Color?
    let title: LocalizedStringKey
    let line: LocalizedStringKey
    let glyph: String
    @ViewBuilder var content: Content

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: NirRadius.card, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            band
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(NirColor.surface)
        .clipShape(shape)
        .overlay(shape.strokeBorder(NirColor.rule, lineWidth: 1))
    }

    @ViewBuilder private var band: some View {
        let header = HStack(alignment: .center, spacing: 14) {
            Image(systemName: glyph)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 36, height: 36)
                .background(Color(hex: 0xFFFDFB).opacity(fill == nil ? 0 : 0.62), in: Circle())
                .overlay { if fill == nil { Circle().strokeBorder(NirColor.ink, lineWidth: 1) } }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).nirType(NirType.h3).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(line).font(.ui(13.5, .uiMedium, relativeTo: .footnote)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)

        if let fill {
            header.foregroundStyle(NirColor.onField).environment(\.colorScheme, .light).background(fill)
        } else {
            header.foregroundStyle(NirColor.ink).overlay(alignment: .bottom) { KitHairline() }
        }
    }
}

extension MoreView {
    /// The picture, name and the figures you gave. A figure you never gave is shown as Unknown, a dash.
    private var profile: some View {
        let p = profiles.profile
        let name = p?.name ?? session.user?.name ?? session.user?.identifier ?? ""
        return Button { path.append(.profile) } label: {
            KitPanel {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        AvatarView(seed: p?.avatarSeed, name: name, size: 64)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: name).font(.ui(17, .uiStrong)).foregroundStyle(NirColor.ink)
                            if let age = p?.age { Text(L.t("more.age", age)).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                            if let id = p?.id { Text(verbatim: "ID " + String(id.prefix(8)).uppercased()).font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                        }
                        Spacer(minLength: 0)
                        Chevron()
                    }
                    HStack(spacing: 8) {
                        figure("onboarding.height", p?.heightCm.map { "\(ProfileDraft.fmt($0)) cm" })
                        figure("onboarding.weight", p?.weightKg.map { "\(ProfileDraft.fmt($0)) kg" })
                        figure("onboarding.bmi", p?.bmi.map { String(format: "%.1f", $0.value) })
                    }
                }
            }
        }
        .buttonStyle(.plain).accessibilityIdentifier("open-profile")
    }

    private func figure(_ label: LocalizedStringKey, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).nirType(NirType.dataCaption).foregroundStyle(NirColor.dim)
            Text(verbatim: value ?? "\u{2013}").font(.figure(15, relativeTo: .subheadline)).foregroundStyle(value == nil ? NirColor.dim2 : NirColor.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.sm, style: .continuous))
        .accessibilityElement(children: .combine)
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
