import SwiftUI

/// Four cards, shown once, never blocking. Skip is always there.
struct FirstRunView: View {
    @Environment(AppState.self) private var app
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("lang") private var lang = "en"
    @AppStorage("remindersOn") private var reminders = true
    @State private var page = Int(Launch.value("-frpage") ?? "0") ?? 0
    @State private var arrived = false
    @State private var connecting = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { i in
                        Capsule().fill(i == page ? Color.accent : Color.neem100).frame(width: i == page ? 22 : 8, height: 8)
                    }
                }.accessibilityElement(children: .ignore).accessibilityLabel(Text(L.t("firstrun.step", page + 1, 4)))
                Spacer()
            }
            .overlay(alignment: .trailing) { Button { app.finishFirstRun() } label: { Text("firstrun.skip") }.buttonStyle(.quiet).padding(.trailing, Space.margin) }
            .frame(height: Space.target).padding(.top, Space.s)

            TabView(selection: $page) {
                card1.tag(0); card2.tag(1); card3.tag(2); card4.tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .onChange(of: page) { _, _ in Haptic.selection() }

            VStack(spacing: Space.s) {
                Button { Task { await primary() } } label: { Text(primaryKey) }.buttonStyle(.primary).disabled(connecting).accessibilityIdentifier("firstrun-primary")
                if page == 3 { Button { app.finishFirstRun() } label: { Text("firstrun.not_now") }.buttonStyle(.quiet) }
            }.padding(.horizontal, Space.margin).padding(.bottom, Space.l)
        }
        .background(Color.paper.ignoresSafeArea())
        .onAppear { withAnimation(Motion.spring.delay(0.1)) { arrived = true } }
    }

    private var primaryKey: LocalizedStringKey { page == 3 ? "health.connect" : "firstrun.next" }

    private func primary() async {
        switch page {
        case 2:
            if reminders { _ = await Reminders.ask() }
            withAnimation(Motion.settle) { page = 3 }
        case 3:
            connecting = true
            try? await HealthSyncCenter.shared.requestAccess()
            connecting = false
            app.finishFirstRun()
        default: withAnimation(Motion.settle) { page += 1 }
        }
    }

    private func titled(_ title: LocalizedStringKey, _ body: LocalizedStringKey?) -> some View {
        VStack(spacing: Space.s) {
            Text(title).font(.display(32, relativeTo: .largeTitle)).foregroundStyle(Color.ink).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            if let body { Text(body).font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center) }
        }
    }

    private var card1: some View {
        ScrollView { VStack(spacing: Space.xl) {
            NirmayaView(state: .idle, size: 180).scaleEffect(arrived || reduce ? 1 : 0.7).opacity(arrived || reduce ? 1 : 0).padding(.top, Space.xl)
            titled("firstrun.1.title", "firstrun.1.body")
        }.padding(.horizontal, Space.margin) }
    }

    private var card2: some View {
        ScrollView { VStack(spacing: Space.xl) {
            NirmayaView(state: .idle, size: 96).padding(.top, Space.l)
            titled("firstrun.2.title", nil)
            VStack(alignment: .leading, spacing: Space.l) {
                line("person.2", "firstrun.2.a"); line("arrow.uturn.backward", "firstrun.2.b"); line("list.bullet.rectangle", "firstrun.2.c")
            }
        }.padding(.horizontal, Space.margin) }
    }

    private func line(_ icon: String, _ key: LocalizedStringKey) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Color.accentText).frame(width: 44, height: 44).background(Color.neem50, in: Circle()).accessibilityHidden(true)
            Text(key).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var card3: some View {
        ScrollView { VStack(spacing: Space.l) {
            titled("firstrun.3.title", nil).padding(.top, Space.xl)
            RowGroup {
                ForEach(Config.languages.prefix(5), id: \.code) { l in
                    Button { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } label: {
                        Row(title: Text(verbatim: l.name), subtitle: Text(verbatim: englishName(l.code))) {
                            Image(systemName: lang == l.code ? "largecircle.fill.circle" : "circle").foregroundStyle(lang == l.code ? Color.accent : Color.muted)
                        }
                    }.buttonStyle(.plain).accessibilityAddTraits(lang == l.code ? .isSelected : [])
                }
            }
            Card { ToggleRow(title: "firstrun.3.reminders", hint: "firstrun.3.reminders_hint", isOn: $reminders) }
            Text("settings.translation_note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
        }.padding(.horizontal, Space.margin) }
    }

    private func englishName(_ c: String) -> String { ["en": "English", "hi": "Hindi", "ml": "Malayalam", "ta": "Tamil", "te": "Telugu", "kn": "Kannada", "bn": "Bengali", "mr": "Marathi"][c] ?? c }

    private var card4: some View {
        ScrollView { VStack(spacing: Space.l) {
            NirmayaView(state: .idle, size: 64).padding(.top, Space.l)
            titled("health.primer.title", "health.primer.body")
            RowGroup { ForEach(HType.allCases) { t in Row(icon: t.icon, title: Text(LocalizedStringKey(t.nameKey))) } }
            Text("health.primer.never").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(Color.muted).multilineTextAlignment(.center)
        }.padding(.horizontal, Space.margin) }
    }
}
