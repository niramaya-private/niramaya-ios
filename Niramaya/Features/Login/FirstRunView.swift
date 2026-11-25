import SwiftUI

/// Four pages, shown once, never blocking: welcome, how it works, language and reminders, Apple Health.
/// Skip is always there.
struct FirstRunView: View {
    @Environment(AppState.self) private var app
    @Environment(Session.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("lang") private var lang = "en"
    @AppStorage("remindersOn") private var reminders = true
    @State private var page = Int(Launch.value("-frpage") ?? "0") ?? 0
    @State private var connecting = false
    @State private var engine = NirmayaMascotEngine()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { app.finishFirstRun() } label: { Text("firstrun.skip") }
                    .font(.ui(16, .uiMedium)).foregroundStyle(NirColor.dim2).frame(minHeight: 44)
                    .accessibilityIdentifier("firstrun-skip")
            }
            .padding(.horizontal, 24)

            TabView(selection: $page) {
                card1.tag(0); card2.tag(1); card3.tag(2); card4.tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .never))
            .onChange(of: page) { _, _ in Haptic.selection() }

            VStack(spacing: 4) {
                Button { Task { await primary() } } label: { Text(primaryKey).frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).disabled(connecting).accessibilityIdentifier("firstrun-primary")
                if page == 3 { Button { app.finishFirstRun() } label: { Text("firstrun.not_now") }.buttonStyle(.kitQuiet) }
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .frame(maxWidth: 520).frame(maxWidth: .infinity)
        .background(NirColor.background.ignoresSafeArea())
        .onAppear {
            let dots = UIPageControl.appearance(whenContainedInInstancesOf: [UIViewController.self])
            dots.currentPageIndicatorTintColor = UIColor(NirColor.ink)
            dots.pageIndicatorTintColor = UIColor(NirColor.line)
        }
    }

    private var primaryKey: LocalizedStringKey { page == 3 ? "health.connect" : "firstrun.next" }

    private func primary() async {
        switch page {
        case 2:
            if reminders { _ = await Reminders.ask() }
            withAnimation(.smooth(duration: 0.24)) { page = 3 }
        case 3:
            connecting = true
            try? await HealthSyncCenter.shared.requestAccess()
            connecting = false
            app.finishFirstRun()
        default: withAnimation(.smooth(duration: 0.24)) { page += 1 }
        }
    }

    private func titled(_ title: LocalizedStringKey, _ body: LocalizedStringKey?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.display(36, relativeTo: .largeTitle)).tracking(-36 * 0.045)
                .foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let body { Text(body).font(.ui(17)).foregroundStyle(NirColor.dim2).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var card1: some View {
        ScrollView { VStack(alignment: .leading, spacing: 24) {
            NirmayaMascotView(size: 170, engine: engine) { OrbSignal() }.frame(maxWidth: .infinity).padding(.top, 8)
            titled("firstrun.1.title", "firstrun.1.body")
        }.padding(.horizontal, 24).padding(.bottom, 56) }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var card2: some View {
        ScrollView { VStack(alignment: .leading, spacing: 24) {
            titled("firstrun.2.title", nil).padding(.top, 16)
            KitPanel {
                VStack(alignment: .leading, spacing: 0) {
                    line("person.2", "firstrun.2.a"); KitHairline()
                    line("arrow.uturn.backward", "firstrun.2.b"); KitHairline()
                    line("list.bullet.rectangle", "firstrun.2.c")
                }
            }
        }.padding(.horizontal, 24).padding(.bottom, 56) }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func line(_ icon: String, _ key: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.ink)
                .frame(width: NirSpace.chip, height: NirSpace.chip).overlay(Circle().strokeBorder(NirColor.ink, lineWidth: 1)).accessibilityHidden(true)
            Text(key).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
    }

    private var card3: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) {
            titled("firstrun.3.title", nil).padding(.top, 16)
            RowGroup {
                ForEach(Config.languages.prefix(5), id: \.code) { l in
                    Button { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } label: {
                        Row(title: Text(verbatim: l.name), subtitle: Text(verbatim: englishName(l.code))) { radio(lang == l.code) }
                    }.buttonStyle(.plain).accessibilityAddTraits(lang == l.code ? .isSelected : [])
                }
            }
            KitPanel { ToggleRow(title: "firstrun.3.reminders", hint: "firstrun.3.reminders_hint", isOn: $reminders) }
            Text("settings.translation_note").font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
        }.padding(.horizontal, 24).padding(.bottom, 56) }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func radio(_ on: Bool) -> some View {
        ZStack {
            Circle().strokeBorder(on ? NirColor.ink : NirColor.line, lineWidth: on ? 2 : 1)
            if on { Circle().fill(NirColor.ink).padding(5) }
        }.frame(width: 22, height: 22).accessibilityHidden(true)
    }

    private func englishName(_ c: String) -> String { ["en": "English", "hi": "Hindi", "ml": "Malayalam", "ta": "Tamil", "te": "Telugu", "kn": "Kannada", "bn": "Bengali", "mr": "Marathi"][c] ?? c }

    private var card4: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) {
            titled("health.primer.title", "health.primer.body").padding(.top, 16)
            RowGroup { ForEach(HType.allCases) { t in Row(icon: t.icon, title: Text(LocalizedStringKey(t.nameKey))) } }
            Text("health.primer.never").font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 24).padding(.bottom, 56) }
        .scrollBounceBehavior(.basedOnSize)
    }
}
