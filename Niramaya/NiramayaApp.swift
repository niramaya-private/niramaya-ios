import SwiftUI

@main
struct NiramayaApp: App {
    @State private var session = Session()
    @AppStorage("lang") private var lang = "en"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(\.locale, Locale(identifier: lang))
                .tint(.neem)
        }
    }
}

struct RootView: View {
    @Environment(Session.self) private var session

    var body: some View {
        Group {
            if !session.ready { ProgressView().frame(maxHeight: .infinity) }
            else if session.user == nil { LoginView() }
            else { TabRoot() }
        }
        .animation(.default, value: session.user == nil)
    }
}

/// Debug only: launch arguments let a script sign in and open a screen without typing.
enum Launch {
    static func value(_ flag: String) -> String? {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: flag), i + 1 < a.count { return a[i + 1] }
        #endif
        return nil
    }
}

struct TabRoot: View {
    @State private var tab = Int(Launch.value("-tab") ?? "0") ?? 0
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { TodayView() }.tabItem { Label("tab.today", systemImage: "sun.max") }.tag(0)
            NavigationStack { HealthView() }.tabItem { Label("tab.health", systemImage: "heart.text.square") }.tag(1)
            NavigationStack { RecordsView() }.tabItem { Label("tab.records", systemImage: "doc.text") }.tag(2)
            NavigationStack { AssistantView() }.tabItem { Label("tab.assistant", systemImage: "bubble.left.and.text.bubble.right") }.tag(3)
            MoreView().tabItem { Label("tab.more", systemImage: "ellipsis.circle") }.tag(4)
        }
    }
}
