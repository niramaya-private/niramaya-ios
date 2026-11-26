import SwiftUI

@main
struct NiramayaApp: App {
    @State private var session = Session()
    @State private var app = AppState()
    @State private var toasts = ToastCenter()
    @State private var doses = DoseStore()
    @State private var messages = MessagesStore()
    @State private var profile = ProfileStore()
    @AppStorage("lang") private var lang = "en"
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session).environment(app).environment(toasts).environment(doses).environment(messages).environment(profile)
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
    @Environment(ProfileStore.self) private var profile
    @State private var welcomed = Launch.has("-skipwelcome") || (!Launch.has("-welcome") && UserDefaults.standard.bool(forKey: "welcomeSeen"))
    @State private var mode: AuthMode = Launch.has("-signup") ? .signUp : .signIn

    private var stage: String {
        if !session.ready { return "launching" }
        if session.user == nil { return welcomed ? "signin" : "welcome" }
        switch profile.phase {
        case .idle, .loading: return "launching"
        case .failed: return "profilefailed"
        case .ready: return profile.onboardingCompleted ? "main" : "onboarding"
        }
    }

    var body: some View {
        Group {
            switch stage {
            case "launching": LaunchScreen()
            case "welcome": WelcomeView { m in UserDefaults.standard.set(true, forKey: "welcomeSeen"); mode = m; welcomed = true }
            case "signin": LoginFlow(mode: $mode, onBack: { welcomed = false })
            case "profilefailed": ProfileFailedView()
            case "onboarding": OnboardingFlow(profile: profile.profile)
            default: MainTabs()
            }
        }
        .id(stage)
        .transition(.opacity)
        .animation(.smooth(duration: 0.25), value: stage)
        .background(NirColor.background.ignoresSafeArea())
        .task(id: session.user?.id) {
            guard let id = session.user?.id else { profile.reset(); return }
            await profile.load(userId: id)
        }
    }
}

/// The profile could not be fetched and this phone has no record of a finished sign up. Say so, plainly, and offer a retry.
struct ProfileFailedView: View {
    @Environment(Session.self) private var session
    @Environment(ProfileStore.self) private var profile
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "wifi.slash").font(.system(size: 34, weight: .semibold)).foregroundStyle(NirColor.ink).accessibilityHidden(true)
            Text("profile.failed.title").font(.display(30, relativeTo: .title)).foregroundStyle(NirColor.ink).multilineTextAlignment(.center)
            Text("login.error.offline").font(.ui(17, relativeTo: .body)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button { Task { if let id = session.user?.id { await profile.load(userId: id) } } } label: { Text("common.retry").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("profile-retry")
            Button { Task { await session.signOut() } } label: { Text("settings.signout") }.buttonStyle(.kitQuiet)
            Spacer()
        }
        .padding(.horizontal, 24).frame(maxWidth: 440).frame(maxWidth: .infinity)
        .background(NirColor.background.ignoresSafeArea())
    }
}

/// The system tab bar: Today, Medicines, Care, Messages and More. Nothing in the bar is drawn by the app.
/// Ask is not a tab: it is a quick tile on Today, and it opens full screen.
struct MainTabs: View {
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(MessagesStore.self) private var messages

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.tab) {
            Tab("tab.today", systemImage: "sun.max", value: 0) { NavigationStack { TodayView() } }
            Tab("tab.medicines", systemImage: "pills", value: 1) { NavigationStack { MedicinesView() } }
            Tab("tab.care", systemImage: "cross.case", value: 2) { NavigationStack { RecordsView() } }
            Tab("tab.messages", systemImage: "envelope", value: 3) { NavigationStack { MessagesView() } }  // no red badge: red means clinical risk only, unread shows as the banner on Today and a count here
            Tab("tab.more", systemImage: "ellipsis", value: 4) { MoreView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .overlay(alignment: .bottom) { ToastHost().padding(.bottom, 96).allowsHitTesting(true) }
        .sheet(isPresented: $app.showShare) { ShareSheet() }
        .fullScreenCover(isPresented: $app.showAsk) { AskScreen() }
        .fullScreenCover(isPresented: $app.showSafetyNotice) { SafetyNoticeView() }
        .fullScreenCover(item: Binding(get: { app.showAsk ? nil : app.emergency }, set: { app.emergency = $0 })) { info in EmergencyView(info: info) }
        .task {
            await app.loadFlags()
            await doses.flushQueue()
            await HealthSyncCenter.shared.syncOnOpen(app)
            if Launch.open == "emergency" { app.raiseEmergency("I have chest pain", selfHarm: false) }
            if Launch.open == "qr" { app.showShare = true }
        }
    }
}
