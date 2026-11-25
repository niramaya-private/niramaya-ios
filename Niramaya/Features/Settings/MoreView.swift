import SwiftUI

enum MoreRoute: Hashable { case language, health, safetyInfo, appointments, privacy, about }

struct MoreView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @AppStorage("lang") private var lang = "en"
    @AppStorage("remindersOn") private var reminders = false
    @State private var path: [MoreRoute] = {
        switch Launch.open { case "privacy": [.privacy]; case "health", "healthdenied": [.health]; case "safetyinfo": [.safetyInfo]; case "appointments": [.appointments]; case "settings": [.language]; default: [] }
    }()
    @State private var patient: Patient?
    @State private var confirmSignOut = false

    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }
    private var age: Int? {
        guard let s = patient?.dateOfBirth else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: s) else { return nil }
        return Calendar.current.dateComponents([.year], from: d, to: Date()).year
    }

    var body: some View {
        NavigationStack(path: $path) { content }
    }

    @ViewBuilder private var content: some View {
        ScreenScroll(spacing: Space.l) {
            PageHeader("more.title")
            profile
            SectionLabel("more.settings")
            RowGroup {
                Button { path.append(.language) } label: { Row(icon: "globe", title: Text("settings.language")) { Text(verbatim: langName).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted); Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-settings")
                Row(icon: "bell", title: Text("more.reminders")) {
                    Toggle("", isOn: Binding(get: { reminders }, set: { on in
                        reminders = on; Haptic.selection()
                        if on { Task { _ = await Reminders.ask(); await Reminders.schedule(doses.today) } }
                    })).labelsHidden().tint(.accent).accessibilityLabel(Text("more.reminders"))
                }
                Button { path.append(.health) } label: { Row(icon: "heart.text.square", title: Text("more.health")) { Chevron() } }.buttonStyle(.plain)
            }
            SectionLabel("more.your_info")
            RowGroup {
                Button { path.append(.safetyInfo) } label: { Row(icon: "cross.case", title: Text("more.safety_info")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-safety-info")
                Button { path.append(.appointments) } label: { Row(icon: "calendar", title: Text("more.appointments")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-appointments")
                Button { app.showShare = true } label: { Row(icon: "qrcode", title: Text("more.qr")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-qr")
                Button { path.append(.privacy) } label: { Row(icon: "lock.shield", title: Text("more.privacy")) { Chevron() } }.buttonStyle(.plain).accessibilityIdentifier("open-privacy")
            }
            SectionLabel("more.account")
            RowGroup {
                Button { path.append(.about) } label: { Row(icon: "info.circle", title: Text("more.about")) { Chevron() } }.buttonStyle(.plain)
                Button { confirmSignOut = true } label: {
                    Row(icon: "rectangle.portrait.and.arrow.right", title: Text("settings.signout")).foregroundStyle(Color.stop)
                }.buttonStyle(.plain).accessibilityIdentifier("signout")
            }
            DisclaimerFooter().padding(.top, Space.m)
        }
        .navigationBarHidden(true)
        .navigationDestination(for: MoreRoute.self) { r in
            switch r {
            case .language: LanguageView()
            case .health: HealthStatusView()
            case .safetyInfo: SafetyInfoView()
            case .appointments: AppointmentsView()
            case .privacy: PrivacyView()
            case .about: AboutView()
            }
        }
        .task { patient = try? await APIClient.shared.get("/api/patients/me", as: Patient.self) }
        .confirmationDialog(Text("more.signout.confirm"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("settings.signout", role: .destructive) { Task { await session.signOut() } }
            Button("common.cancel", role: .cancel) {}
        }
    }
}

extension MoreView {
    private var profile: some View {
        let name = session.user?.name ?? session.user?.identifier ?? ""
        return Card {
            HStack(spacing: Space.m) {
                Initials(name: name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).font(.rowTitle).foregroundStyle(Color.ink)
                    if let age { Text(L.t("more.age", age)).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
                    if let id = patient?.id { Text(verbatim: "ID " + String(id.prefix(8)).uppercased()).font(.data(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
                }
            }
        }
    }
}

struct LanguageView: View {
    @Environment(Session.self) private var session
    @AppStorage("lang") private var lang = "en"
    private let english: [String: String] = ["en": "English", "hi": "Hindi", "ml": "Malayalam", "ta": "Tamil", "te": "Telugu", "kn": "Kannada", "bn": "Bengali", "mr": "Marathi"]
    var body: some View {
        ScreenScroll(spacing: Space.l) {
            PageHeader("settings.language")
            RowGroup {
                ForEach(Config.languages, id: \.code) { l in
                    Button { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } label: {
                        Row(title: Text(verbatim: l.name), subtitle: Text(verbatim: english[l.code] ?? "")) {
                            Image(systemName: lang == l.code ? "largecircle.fill.circle" : "circle").foregroundStyle(lang == l.code ? Color.accent : Color.muted)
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
        ScreenScroll(spacing: Space.l) {
            PageHeader("more.about")
            Card {
                Text("app.disclaimer").font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                Text("app.synthetic").font(.bodyUI).foregroundStyle(Color.muted)
            }
            Card {
                Text(L.t("settings.version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")).font(.data(15, relativeTo: .subheadline)).foregroundStyle(Color.ink)
                Text(L.t("settings.server", Config.baseURL.absoluteString)).font(.data(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
