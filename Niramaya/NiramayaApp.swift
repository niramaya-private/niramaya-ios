import SwiftUI

@main
struct NiramayaApp: App {
    @State private var session = Session()
    @State private var app = AppState()
    @State private var toasts = ToastCenter()
    @State private var doses = DoseStore()
    @State private var messages = MessagesStore()
    @AppStorage("lang") private var lang = "en"
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session).environment(app).environment(toasts).environment(doses).environment(messages)
                .environment(\.locale, Locale(identifier: lang))
                // INK, never a hue: the tint is the ink, so no system control turns blue.
                .tint(NirColor.ink)
                .background(NirColor.background)
                .modifier(CalmMotion())
                .onChange(of: phase) { _, p in
                    if p == .background { toasts.flush() }
                    if p == .active, session.user != nil { messages.startPolling { app.offline } }
                    if p != .active { messages.stopPolling() }
                    if p == .active, session.user != nil { Task { await HealthSyncCenter.shared.syncOnOpen(app) } }
                }
                .onChange(of: app.offline) { old, new in
                    if old && !new { Task { await doses.flushQueue(); await doses.load(offline: false); await messages.load(offline: false); toasts.say(L.t("offline.back")) } }
                }
                .task(id: session.user?.id) {
                    if session.user != nil {
                        HealthSyncCenter.shared.startObserving(app)
                        if phase == .active { messages.startPolling { app.offline } }
                    } else { messages.reset() }
                }
        }
    }
}

struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @State private var welcomed = Launch.has("-skipwelcome") || (!Launch.has("-welcome") && UserDefaults.standard.bool(forKey: "welcomeSeen"))

    private var stage: String {
        if !session.ready { return "launching" }
        if session.user == nil { return welcomed ? "signin" : "welcome" }
        return app.firstRunDone ? "main" : "firstrun"
    }

    var body: some View {
        Group {
            switch stage {
            case "launching": LaunchScreen()
            case "welcome": WelcomeView { UserDefaults.standard.set(true, forKey: "welcomeSeen"); welcomed = true }
            case "signin": LoginFlow()
            case "firstrun": FirstRunView()
            default: MainTabs()
            }
        }
        .id(stage)
        .transition(.opacity)
        .animation(.smooth(duration: 0.45), value: stage)
        .background(NirColor.background.ignoresSafeArea())
    }
}

/// The system tab bar: Today, Medicines, Ask, Records and More. Nothing in the bar is drawn by the app.
struct MainTabs: View {
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("tab.today", systemImage: "sun.max", value: 0) { NavigationStack { TodayView() } }
            Tab("tab.medicines", systemImage: "pills", value: 1) { NavigationStack { MedicinesView() } }
            Tab("tab.ask", systemImage: "sparkles", value: 2) { NavigationStack { AskView() } }
            Tab("tab.records", systemImage: "folder", value: 3) { NavigationStack { RecordsView() } }
            Tab("tab.more", systemImage: "ellipsis", value: 4) { MoreView() }.badge(messages.unread)
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .overlay(alignment: .bottom) { ToastHost().padding(.bottom, 96).allowsHitTesting(true) }
        .sheet(isPresented: $app.showShare) { ShareSheet() }
        .fullScreenCover(isPresented: $app.showSafetyNotice) { SafetyNoticeView() }
        .fullScreenCover(item: $app.emergency) { info in EmergencyView(info: info) }
        .task {
            await app.loadFlags()
            await doses.flushQueue()
            await HealthSyncCenter.shared.syncOnOpen(app)
            if Launch.open == "emergency" { app.raiseEmergency("I have chest pain", selfHarm: false) }
            if Launch.open == "qr" { app.showShare = true }
        }
    }
}
