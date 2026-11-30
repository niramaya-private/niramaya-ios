import SwiftUI

@main
struct NiramayaApp: App {
    @State private var session = Session()
    @State private var app = AppState()
    @State private var toasts = ToastCenter()
    @State private var doses = DoseStore()
    @State private var messages = MessagesStore()
    @State private var profile = ProfileStore()
    @State private var badges = BadgeStore()
    @State private var threads = ThreadsStore()
    @State private var tasks = TasksStore()
    @State private var caregivers = CaregiverStore()
    @State private var referrals = ReferralsStore()
    @State private var realtime = RealtimeClient()
    @State private var notifications = NotificationsStore()
    @AppStorage("lang") private var lang = "en"

    init() {
        // Tab badges are pine (mint in dark), like every other count in the app. Red is for clinical risk only.
        let fill = UIColor { t in UIColor(NirColor.accent).resolvedColor(with: t) }
        let text = UIColor { t in UIColor(NirColor.onAccent).resolvedColor(with: t) }
        UITabBarItem.appearance().badgeColor = fill
        UITabBarItem.appearance().setBadgeTextAttributes([.foregroundColor: text], for: .normal)
        let item = UITabBarItemAppearance(); item.normal.badgeBackgroundColor = fill; item.normal.badgeTextAttributes = [.foregroundColor: text]
        let bar = UITabBarAppearance(); bar.configureWithDefaultBackground(); bar.stackedLayoutAppearance = item; bar.inlineLayoutAppearance = item; bar.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = bar; UITabBar.appearance().scrollEdgeAppearance = bar
    }
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session).environment(app).environment(toasts).environment(doses).environment(messages).environment(profile)
                .environment(badges).environment(threads).environment(tasks).environment(caregivers).environment(referrals).environment(realtime).environment(notifications)
                .environment(\.locale, Locale(identifier: lang))
                // INK, never a hue: the tint is the ink, so no system control turns blue.
                .tint(NirColor.ink)
                .background(NirColor.background)
                .modifier(CalmMotion())
                .onChange(of: phase) { _, p in
                    if p == .background { toasts.flush(); doses.flushPending(toasts: toasts) }
                    if p == .active, session.user != nil { messages.startPolling { app.offline || realtime.status == .open }; badges.startPolling { app.offline || realtime.status == .open }; realtime.start() }
                    if p != .active { messages.stopPolling(); badges.stopPolling(); realtime.stop() }
                    if p == .active, session.user != nil { Task { await HealthSyncCenter.shared.syncOnOpen(app) } }
                }
                .onChange(of: app.offline) { old, new in
                    if old && !new { Task { await doses.flushQueue(); await doses.load(offline: false); await messages.load(offline: false); await badges.refresh(); toasts.say(L.t("offline.back")) } }
                }
                .task(id: session.user?.id) {
                    if session.user != nil {
                        // Today's data starts loading now, while the profile loads and the splash plays. Today joins this load.
                        Task { await doses.load(offline: app.offline) }
                        HealthSyncCenter.shared.startObserving(app)
                        #if DEBUG
                        if Launch.has("-writehealth") { try? await HealthSyncCenter.shared.writeSamples() }
                        #endif
                        realtime.badgeStore = badges; realtime.notifications = notifications
                        if phase == .active { messages.startPolling { app.offline || realtime.status == .open }; badges.startPolling { app.offline || realtime.status == .open }; realtime.start() }
                    } else { realtime.reset(); messages.reset(); badges.reset(); threads.reset(); tasks.reset(); caregivers.reset(); referrals.reset(); notifications.reset() }
                }
                // The socket pushes the moment a row is committed: refresh what the Messages tab shows. Counts are applied by the client itself.
                .task(id: session.user?.id) {
                    guard session.user != nil else { return }
                    for await e in realtime.events() {
                        switch e {
                        case .messageNew, .messageRead: await threads.load()
                        case .notification: await messages.load(offline: app.offline)
                        case .resync: await threads.load(); await messages.load(offline: app.offline); await badges.refresh()
                        default: break
                        }
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app
    @Environment(ProfileStore.self) private var profile
    @Environment(DoseStore.self) private var doses
    @Environment(ToastCenter.self) private var toasts
    /// The welcome cards come first every time nobody is signed in (first run, after sign out, after an expired session).
    /// Back from the sign in form returns to the last card. Nothing here is saved to disk.
    @State private var welcomed = Launch.has("-skipwelcome")
    @State private var cameBack = false
    @State private var mode: AuthMode = Launch.has("-signup") ? .signUp : .signIn
    /// The splash plays once per launch. Signing out never brings it back.
    @State private var splashHeld = true
    private let frozenSplash = Launch.value("-splashat") != nil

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
        ZStack {
            Group {
                switch stage {
                case "launching": if splashHeld { Color("LaunchPine").ignoresSafeArea() } else { SplashView(still: true) }
                case "welcome":
                    WelcomeView(onFinished: { m in mode = m; welcomed = true }, startPage: cameBack ? WelcomeView.count - 1 : 0)
                        .overlay(alignment: .top) { ToastHost().padding(.top, 58) }
                case "signin":
                    LoginFlow(mode: $mode, onBack: { cameBack = true; welcomed = false })
                        .overlay(alignment: .top) { ToastHost().padding(.top, 58) }
                case "profilefailed": ProfileFailedView()
                case "onboarding": OnboardingFlow(profile: profile.profile)
                default: MainTabs()
                }
            }
            .id(stage)
            .transition(.opacity)
            .animation(.smooth(duration: 0.25), value: stage)

            if splashHeld {
                SplashView()
                    .transition(.opacity.animation(.easeOut(duration: 0.25)))
                    .zIndex(1)
            }
        }
        .background(NirColor.background.ignoresSafeArea())
        .task {
            guard !frozenSplash else { return }
            try? await Task.sleep(for: .seconds(SplashView.length))
            while !session.ready { try? await Task.sleep(for: .milliseconds(50)) }
            splashHeld = false
        }
        .task(id: session.user?.id) {
            guard let id = session.user?.id else { return }
            await profile.load(userId: id)
        }
        // Signed out, by choice or because the session could not be renewed: forget everything about the person and start at the first card.
        .onChange(of: session.user?.id) { old, new in
            guard old != nil, new == nil else { return }
            profile.reset(); doses.wipe(); app.wipe(); HealthSyncCenter.shared.wipe()
            welcomed = false; cameBack = false; mode = .signIn
        }
        .onChange(of: session.expired) { _, now in
            guard now else { return }
            session.expired = false
            toasts.say(L.t("session.expired"))
        }
        .task {
            #if DEBUG
            // `-autosignout <seconds>` and `-autoexpire <seconds>` walk the two sign out paths without a touch driver.
            if let s = Launch.value("-autosignout").flatMap(Double.init) { try? await Task.sleep(for: .seconds(s)); await session.signOut() }
            if let s = Launch.value("-autoexpire").flatMap(Double.init) {
                try? await Task.sleep(for: .seconds(s))
                Keychain.remove("access"); Keychain.remove("refresh"); session.user = nil; session.expired = true; await LocalData.wipe()
            }
            #endif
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
    @Environment(BadgeStore.self) private var badges
    @Environment(ThreadsStore.self) private var threads
    @Environment(RealtimeClient.self) private var realtime

    var body: some View {
        @Bindable var app = app
        let b = badges.value
        TabView(selection: $app.tab) {
            Tab("tab.today", systemImage: "sun.max", value: 0) { NavigationStack { TodayView() } }
            Tab("tab.medicines", systemImage: "pills", value: 1) { NavigationStack { MedicinesView() } }
            Tab("tab.care", systemImage: "cross.case", value: 2) { NavigationStack { CareHomeView() } }
                .badge(b.tasksOverdue + b.tasksOpen)
            Tab("tab.messages", systemImage: "envelope", value: 3) { NavigationStack { MessagesView() } }
                .badge(max(b.messagesUnread, threads.unreadTotal))  // conversations only; system items are the bell on Today. No red badge: red means clinical risk only
            Tab("tab.more", systemImage: "ellipsis", value: 4) { MoreView() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sensoryFeedback(.selection, trigger: app.tab)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: b.tasksOverdue + b.tasksOpen + max(b.messagesUnread, threads.unreadTotal))
        .overlay(alignment: .bottom) { ToastHost().padding(.bottom, 96).allowsHitTesting(true) }
        .nirSheet(isPresented: $app.showShare, detents: [.medium, .large]) { ShareSheet() }
        .fullScreenCover(isPresented: $app.showAsk) { AskScreen() }
        .fullScreenCover(isPresented: $app.showSafetyNotice) { SafetyNoticeView() }
        .fullScreenCover(item: Binding(get: { app.showAsk ? nil : app.emergency }, set: { app.emergency = $0 })) { info in EmergencyView(info: info) }
        .task {
            // The badge poller (started at sign in) reads the counts right away and Today reads the safety flags, so neither is asked for twice here.
            #if DEBUG
            DebugFakes.schedule(realtime)
            #endif
            // Anything queued while offline goes out first, then Today is read again so a sent dose is not shown as pending.
            if !doses.queue.isEmpty { await doses.flushQueue(); await doses.load(offline: false) }
            await HealthSyncCenter.shared.syncOnOpen(app)
            if Launch.open == "emergency" { app.raiseEmergency("I have chest pain", selfHarm: false) }
            if Launch.open == "qr" { app.showShare = true }
        }
    }
}
