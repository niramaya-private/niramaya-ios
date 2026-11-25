import SwiftUI

@main
struct NiramayaApp: App {
    @State private var session = Session()
    @State private var app = AppState()
    @State private var toasts = ToastCenter()
    @State private var doses = DoseStore()
    @AppStorage("lang") private var lang = "en"
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session).environment(app).environment(toasts).environment(doses)
                .environment(\.locale, Locale(identifier: lang))
                .tint(.accent)
                .background(Color.paper)
                .onChange(of: phase) { _, p in
                    if p == .background { toasts.flush() }
                    if p == .active, session.user != nil { Task { await HealthSyncCenter.shared.syncOnOpen(app) } }
                }
                .onChange(of: app.offline) { old, new in
                    if old && !new { Task { await doses.flushQueue(); await doses.load(offline: false); toasts.say(L.t("offline.back")) } }
                }
                .task(id: session.user?.id) {
                    if session.user != nil { HealthSyncCenter.shared.startObserving(app) }
                }
        }
    }
}

struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(AppState.self) private var app

    var body: some View {
        Group {
            if !session.ready { ProgressView().frame(maxHeight: .infinity).background(Color.paper) }
            else if session.user == nil { LoginFlow() }
            else if !app.firstRunDone { FirstRunView() }
            else { TabRoot() }
        }
        .animation(Motion.settle, value: session.user == nil)
        .animation(Motion.settle, value: app.firstRunDone)
        .background(Color.paper.ignoresSafeArea())
    }
}

struct TabRoot: View {
    @Environment(AppState.self) private var app
    @Environment(DoseStore.self) private var doses
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var visited: Set<Int> = []
    @State private var resetToken = [0, 0, 0, 0, 0]
    @State private var keyboard = false

    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            ZStack {
                ForEach(0..<5, id: \.self) { i in
                    if visited.contains(i) || app.tab == i {
                        tabContent(i)
                            .id(resetToken[i])
                            .opacity(app.tab == i ? 1 : 0)
                            .allowsHitTesting(app.tab == i)
                            .accessibilityHidden(app.tab != i)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.12), value: app.tab)
            if !keyboard { NiramayaTabBar(resetToken: $resetToken).zIndex(1) }
        }
        .overlay(alignment: .bottom) { ToastHost().padding(.bottom, keyboard ? 12 : 100).allowsHitTesting(true) }
        .onChange(of: app.tab) { _, t in visited.insert(t) }
        .onAppear { visited.insert(app.tab) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = false }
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

    @ViewBuilder private func tabContent(_ i: Int) -> some View {
        switch i {
        case 0: NavigationStack { TodayView() }
        case 1: NavigationStack { MedicinesView() }
        case 2: NavigationStack { AskView() }
        case 3: NavigationStack { RecordsView() }
        default: MoreView()
        }
    }
}

struct NiramayaTabBar: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Binding var resetToken: [Int]

    private let items: [(String, String, LocalizedStringKey)] = [("sun.max", "today", "tab.today"), ("pills", "medicines", "tab.medicines"), ("", "ask", "tab.ask"), ("folder", "records", "tab.records"), ("ellipsis", "more", "tab.more")]

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<5, id: \.self) { i in
                Button { tap(i) } label: { item(i) }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(i == 2 ? Text("tab.ask.a11y") : Text(items[i].2))
                    .accessibilityValue(Text(app.tab == i ? "a11y.selected" : ""))
                    .accessibilityHint(Text(verbatim: "\(i + 1) / 5"))
                    .accessibilityAddTraits(app.tab == i ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.horizontal, Space.s).padding(.top, 6).padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background(Color.paper.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Color.line).frame(height: 1) }
        .dynamicTypeSize(...DynamicTypeSize.large)   // the tab bar keeps its size
    }

    @ViewBuilder private func item(_ i: Int) -> some View {
        let active = app.tab == i
        if i == 2 {
            VStack(spacing: 2) {
                ZStack {
                    Circle().fill(Color.paper).frame(width: 66, height: 66)
                    NirmayaOrb(state: app.offline ? .sleeping : .idle, size: 60)
                        .overlay(Circle().strokeBorder(Color.accent, lineWidth: active ? 2 : 0))
                        .opacity(app.offline ? 0.55 : 1)
                }
                .offset(y: -14).frame(height: 40)
                Text("tab.ask").font(.ui(11, active ? .semibold : .medium)).foregroundStyle(active ? Color.accentText : Color.muted).padding(.top, 14)
            }
        } else {
            VStack(spacing: 2) {
                Image(systemName: items[i].0).font(.system(size: 20, weight: .regular))
                    .foregroundStyle(active ? Color.accentText : Color.muted)
                    .frame(width: 56, height: 32).background(active ? Color.neem50 : Color.clear, in: Capsule())
                Text(items[i].2).font(.ui(11, active ? .semibold : .medium)).foregroundStyle(active ? Color.accentText : Color.muted).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(minHeight: Space.target)
        }
    }

    private func tap(_ i: Int) {
        if app.tab == i { resetToken[i] += 1 } else { Haptic.selection(); app.tab = i }
    }
}
