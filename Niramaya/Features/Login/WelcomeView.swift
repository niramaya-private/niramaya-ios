import SwiftUI
import UIKit

/// The first thing a signed-out person sees: a dark landing page, then three short pages, then sign in.
/// Create account and I already have an account are always there. The dark first page is the stage, the rest sit on the cream canvas.
struct WelcomeView: View {
    let onFinished: (AuthMode) -> Void

    @State private var page = Int(Launch.value("-welcomepage") ?? "0") ?? 0
    @State private var seen: Set<Int> = []
    @Environment(\.colorScheme) private var colorScheme

    private static let pageCount = 4
    private var onStage: Bool { page == 0 }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 12)

            TabView(selection: $page) {
                WelcomeLanding(play: seen.contains(0)).tag(0)
                WelcomePage(index: 1, title: "welcome.1.title", message: "welcome.1.body", play: seen.contains(1)).tag(1)
                WelcomePage(index: 2, title: "welcome.2.title", message: "welcome.2.body", play: seen.contains(2)).tag(2)
                WelcomePage(index: 3, title: "welcome.3.title", message: "welcome.3.body", play: seen.contains(3)).tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .never))

            VStack(spacing: 4) {
                Button { onFinished(.signUp) } label: { Text("welcome.create").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(onStage ? .mint : .primary, fullWidth: true))
                .accessibilityIdentifier("welcome-create")
                Button { onFinished(.signIn) } label: { Text("welcome.have_account") }
                    .buttonStyle(.kit(.secondary, fullWidth: true))
                    .environment(\.colorScheme, onStage ? .dark : colorScheme)
                    .accessibilityIdentifier("welcome-signin")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background((onStage ? NirColor.stage : NirColor.background).ignoresSafeArea())
        .animation(.easeOut(duration: 0.24), value: onStage)
        .onAppear { seen.insert(page); styleDots() }
        .onChange(of: page) { _, new in seen.insert(new); styleDots() }
    }

    private func styleDots() {
        let dots = UIPageControl.appearance(whenContainedInInstancesOf: [UIViewController.self])
        dots.currentPageIndicatorTintColor = UIColor(onStage ? NirColor.stageInk : NirColor.ink)
        dots.pageIndicatorTintColor = UIColor(onStage ? NirColor.stageDim : NirColor.line)
    }
}

/// Page one: the wordmark and a calm next-dose figure on the ink stage, with a grid of mono tiles behind it.
private struct WelcomeLanding: View {
    let play: Bool
    @State private var tilesIn = false  // kept so the page still animates in once
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            VStack(alignment: .center, spacing: 14) {
                Spacer(minLength: 0)
                AskArtefact().frame(height: 170)
                Text("app.name_dot")
                    .font(.display(68, relativeTo: .largeTitle))
                    .tracking(-68 * 0.01)
                    .foregroundStyle(NirColor.stageInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("8:00")
                        .font(.figure(34, relativeTo: .title))
                        .foregroundStyle(NirColor.mint)
                    Text("welcome.next_dose")
                        .font(.ui(15, .uiMedium, relativeTo: .subheadline))
                        .foregroundStyle(NirColor.stageInk)
                }
                .accessibilityElement(children: .combine)
                Text("welcome.0.body")
                    .font(.ui(17, relativeTo: .body))
                    .foregroundStyle(NirColor.stageInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
                Spacer(minLength: 0)
                Color.clear.frame(height: 70)
            }
            .padding(.horizontal, 24)
        }
        .environment(\.colorScheme, .dark)
        .background(NirColor.stage)
        .onChange(of: play, initial: true) { _, now in
            guard now, !tilesIn else { return }
            tilesIn = true
        }
    }
}

/// Pages two to four: an artefact, a display title and a sentence.
private struct WelcomePage: View {
    let index: Int
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let play: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if play {
                        switch index {
                        case 1: DoseArtefact()
                        case 2: QuestionArtefact()
                        default: AskArtefact()
                        }
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 300, alignment: .center)
                .padding(.bottom, 28)
                Text(title)
                    .font(.display(36, relativeTo: .largeTitle))
                    .tracking(-36 * 0.01)
                    .foregroundStyle(NirColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 12)
                Text(message)
                    .font(.ui(17))
                    .foregroundStyle(NirColor.dim2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 56)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct DoseArtefact: View {
    var body: some View {
        ColorField(NirColor.pink, padding: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("today.next_dose").nirType(NirType.dataCaption)
                Text(verbatim: "in 25 min").font(.display(44, relativeTo: .largeTitle)).tracking(-44 * 0.01)
                Text(verbatim: "Metformin 500 mg").font(.figure(17, relativeTo: .body))
                HStack(spacing: 8) {
                    Text("dose.taken").font(.ui(15, .uiStrong)).foregroundStyle(NirColor.background).padding(.horizontal, 18).frame(minHeight: 44).background(NirColor.onField, in: Capsule())
                    Text("today.snooze").font(.ui(15, .uiStrong)).padding(.horizontal, 18).frame(minHeight: 44).overlay(Capsule().strokeBorder(NirColor.onField, lineWidth: 1))
                }
            }
        }
        .riseIn(index: 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("welcome.1.title"))
    }
}

private struct QuestionArtefact: View {
    var body: some View {
        KitPanel(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Text("safety.confirm_things").font(.ui(15, .uiMedium)).foregroundStyle(NirColor.ink)
                Text(verbatim: "Aspirin 75 mg").font(.figure(17, relativeTo: .body)).foregroundStyle(NirColor.ink)
                HStack(spacing: 8) {
                    ForEach(["safety.yes", "safety.no", "safety.not_sure"], id: \.self) { key in
                        Text(LocalizedStringKey(key)).font(.ui(14, .uiStrong)).foregroundStyle(NirColor.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(Capsule().strokeBorder(NirColor.line, lineWidth: 1))
                    }
                }
            }
        }
        .riseIn(index: 0)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("welcome.2.title"))
    }
}

private struct AskArtefact: View {
    @State private var engine = NirmayaMascotEngine()
    var body: some View {
        NirmayaMascotView(size: 150, engine: engine) { OrbSignal() }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}
