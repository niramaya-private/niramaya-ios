import SwiftUI

struct MoreView: View {
    // path-based so a debug launch argument can open a screen directly
    @State private var path: [String] = Launch.value("-open").map { ["qr", "appointments", "settings"].contains($0) ? [$0] : [] } ?? []
    var body: some View {
        NavigationStack(path: $path) {
        List {
            NavigationLink(value: "qr") { Label("more.qr", systemImage: "qrcode") }.accessibilityIdentifier("open-qr")
            NavigationLink(value: "appointments") { Label("more.appointments", systemImage: "calendar") }.accessibilityIdentifier("open-appointments")
            NavigationLink(value: "settings") { Label("more.settings", systemImage: "gearshape") }.accessibilityIdentifier("open-settings")
        }
        .navigationDestination(for: String.self) { v in
            switch v { case "qr": QRView(); case "appointments": AppointmentsView(); default: SettingsView() }
        }
        .navigationTitle("tab.more")
        }
    }
}

struct SettingsView: View {
    @Environment(Session.self) private var session
    @AppStorage("lang") private var lang = "en"
    var body: some View {
        Form {
            Section("settings.language") {
                ForEach(Config.languages, id: \.code) { l in
                    Button { lang = l.code; Task { await session.setLanguage(l.code) } } label: {
                        HStack { Text(l.name).foregroundStyle(Color.ink); Spacer(); if lang == l.code { Image(systemName: "checkmark").foregroundStyle(Color.neem) } }
                    }.accessibilityIdentifier("lang-\(l.code)")
                }
                Text("settings.translation_note").font(.caption).foregroundStyle(Color.muted)
            }
            Section("settings.account") {
                if let u = session.user { Text(u.name ?? u.identifier); Text(u.identifier).font(.caption).foregroundStyle(Color.muted) }
                Button("settings.signout", role: .destructive) { Task { await session.signOut() } }.accessibilityIdentifier("signout")
            }
            Section("settings.about") {
                Text(L.t("settings.version", Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")).font(.caption)
                Text(L.t("settings.server", Config.baseURL.absoluteString)).font(.caption).foregroundStyle(Color.muted)
                Text("app.disclaimer").font(.caption).foregroundStyle(Color.muted)
            }
        }
        .navigationTitle("more.settings")
    }
}
