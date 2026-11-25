import SwiftUI
import UIKit

/// The first thing a signed-out person sees: a dark landing page, then three short pages, then sign in.
/// Skip is always there. The dark first page is the stage, the rest sit on the cream canvas.
struct WelcomeView: View {
    let onFinished: () -> Void

    @State private var page = Int(Launch.value("-welcomepage") ?? "0") ?? 0
    @State private var seen: Set<Int> = []
    @Environment(\.colorScheme) private var colorScheme

    private static let pageCount = 4
    private var isLast: Bool { page == Self.pageCount - 1 }
    private var onStage: Bool { page == 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { onFinished() } label: { Text("welcome.skip") }
                    .font(.ui(16, .uiMedium))
                    .foregroundStyle(onStage ? NirColor.stageInk : NirColor.dim2)
                    .frame(minHeight: 44)
                    .opacity(isLast ? 0 : 1)
                    .disabled(isLast)
                    .accessibilityHint(Text("welcome.skip.hint"))
                    .accessibilityIdentifier("welcome-skip")
            }
            .padding(.horizontal, 24)

            TabView(selection: $page) {
                WelcomeLanding(play: seen.contains(0)).tag(0)
                WelcomePage(index: 1, title: "welcome.1.title", message: "welcome.1.body", play: seen.contains(1)).tag(1)
                WelcomePage(index: 2, title: "welcome.2.title", message: "welcome.2.body", play: seen.contains(2)).tag(2)
                WelcomePage(index: 3, title: "welcome.3.title", message: "welcome.3.body", play: seen.contains(3)).tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .never))

            Button {
                if isLast { onFinished() } else { withAnimation(.timingCurve(0.77, 0, 0.175, 1, duration: 0.24)) { page += 1 } }
            } label: {
                Text(isLast ? "welcome.continue_signin" : "welcome.continue").frame(maxWidth: .infinity)
            }
            .buttonStyle(.kit(.primary, fullWidth: true))
            .environment(\.colorScheme, onStage ? .dark : colorScheme)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .accessibilityIdentifier("welcome-continue")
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
    @State private var tilesIn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let words = ["ASPIRIN", "·DOSE··", "METFORM", "·VISIT··", "HBA1C··", "·PULSE··", "WALK···", "·SLEEP··"]

    var body: some View {
        ZStack {
            grid
            VStack(alignment: .center, spacing: 14) {
                Spacer(minLength: 0)
                Text("app.name_dot")
                    .font(.display(68, relativeTo: .largeTitle))
                    .tracking(-68 * 0.045)
                    .foregroundStyle(NirColor.stageInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("8:00")
                        .font(.figure(34, relativeTo: .title))
                        .foregroundStyle(NirColor.pink)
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
                HStack(spacing: 18) {
                    key(NirColor.pink, "tab.medicines")
                    key(NirColor.blue, "tab.records")
                    key(NirColor.green, "tab.ask")
                }
                Text("app.disclaimer.short")
                    .nirType(NirType.dataCaption)
                    .foregroundStyle(NirColor.stageDim)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 70)
                    .padding(.top, 6)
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

    private var grid: some View {
        GeometryReader { geo in
            let side = (geo.size.width - 40 - 7 * 8) / 8
            let count = max(1, Int(geo.size.height / (side + 8)) + 1)
            VStack(spacing: 8) {
                ForEach(0..<count, id: \.self) { r in
                    let word = Array(Self.words[r % Self.words.count])
                    HStack(spacing: 8) {
                        ForEach(Array(word.enumerated()), id: \.offset) { _, ch in
                            Text(String(ch))
                                .font(.figure(14, relativeTo: .body))
                                .foregroundStyle(NirColor.stageDim.opacity(ch == "·" ? 0.35 : 0.55))
                                .frame(width: side, height: side)
                                .background(NirColor.stageWash.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .opacity(tilesIn ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.36).delay(Double(r) * 0.04), value: tilesIn)
                }
            }
            .padding(.horizontal, 20)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .opacity(0.75)
        .mask {
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.1),
                .init(color: .black.opacity(0.35), location: 0.2),
                .init(color: .clear, location: 0.3),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func key(_ fill: Color, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 8) {
            Circle().fill(fill).frame(width: 9, height: 9)
            Text(title).nirType(NirType.dataCaption).foregroundStyle(NirColor.stageInk)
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
                    .tracking(-36 * 0.045)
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
                Text(verbatim: "in 25 min").font(.display(44, relativeTo: .largeTitle)).tracking(-44 * 0.04)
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
