import SwiftUI

/// The first screen of the app, and the one you come back to after signing out: four story cards you swipe through, each a
/// real photograph from the clinic with a small floating chip that shows the feature, then Create account and I already
/// have an account. Skip jumps to the last card. The language menu sits top right.
struct WelcomeView: View {
    let onFinished: (AuthMode) -> Void
    var startPage = 0

    @State private var page: Int?
    @State private var reached: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("lang") private var lang = "en"

    static let count = 4
    private var current: Int { page ?? 0 }
    private var last: Bool { current == Self.count - 1 }
    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            pager
            controls
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(NirColor.background.ignoresSafeArea())
        .onAppear {
            let start = min(max(Int(Launch.value("-welcomepage") ?? "") ?? startPage, 0), Self.count - 1)
            page = start; reached.insert(start)
        }
        .onChange(of: page) { _, new in if let new { reached.insert(new); Haptic.selection() } }
    }

    // MARK: top

    private var topBar: some View {
        HStack(spacing: 8) {
            MascotBadge(size: 20).padding(.leading, 4).padding(.trailing, 2)
            Text("app.name").font(.display(22, relativeTo: .title3)).tracking(-22 * 0.02).foregroundStyle(NirColor.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            LanguageMenu(lang: $lang, name: langName)
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 6)
        .frame(minHeight: 48)
    }

    // MARK: cards

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<Self.count, id: \.self) { i in
                    StoryPage(index: i, active: current == i && reached.contains(i))
                        .containerRelativeFrame(.horizontal)
                        .id(i)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
    }

    // MARK: bottom

    private var controls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(0..<Self.count, id: \.self) { i in
                    Capsule()
                        .fill(i == current ? NirColor.ink : NirColor.line)
                        .frame(width: i == current ? 22 : 8, height: 8)
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: current)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(L.t("welcome.page", current + 1, Self.count)))

            VStack(spacing: 2) {
                Button {
                    if last { onFinished(.signUp) } else { go(current + 1) }
                } label: { Text(last ? "welcome.create" : "welcome.next").minimumScaleFactor(0.6).frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true))
                    .accessibilityIdentifier(last ? "welcome-create" : "welcome-next")
                Button {
                    if last { onFinished(.signIn) } else { go(Self.count - 1) }
                } label: { Text(last ? "welcome.have_account" : "welcome.skip").minimumScaleFactor(0.6).frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(last ? .secondary : .quiet, fullWidth: true))
                    .accessibilityIdentifier(last ? "welcome-signin" : "welcome-skip")
            }
            .frame(minHeight: 98)
            .animation(nil, value: last)

            Text("welcome.footer")
                .font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                .multilineTextAlignment(.center)
                .opacity(last ? 1 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: last)
                .accessibilityHidden(!last)
        }
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 10)
    }

    private func go(_ i: Int) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.38)) { page = i }
    }
}

/// The globe button with the eight languages. Used on the cards and on sign in.
struct LanguageMenu: View {
    @Binding var lang: String
    let name: String
    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Menu {
            ForEach(Config.languages, id: \.code) { l in
                Button { Haptic.selection(); lang = l.code; Task { await session.setLanguage(l.code) } } label: {
                    if l.code == lang { Label(l.name, systemImage: "checkmark") } else { Text(verbatim: l.name) }
                }
            }
        } label: {
            Group {
                if typeSize.isAccessibilitySize { Image(systemName: "globe") }  // the name would wrap: the globe alone is enough
                else { Label { Text(verbatim: name).lineLimit(1) } icon: { Image(systemName: "globe") } }
            }
                .font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                .padding(.horizontal, 12).frame(minHeight: 32).background(NirColor.wash, in: Capsule())
                .frame(minHeight: 44)
        }
        .accessibilityLabel(Text("login.language"))
        .accessibilityIdentifier("language-menu")
    }
}

// MARK: - One card

private struct StoryPage: View {
    let index: Int
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private static func key(_ index: Int, _ part: String) -> String { "story." + String(index + 1) + "." + part }
    private var images: [String] { ["StoryDoctor", "StoryCheckin", "StoryMedicine", "StoryAsk"] }

    var body: some View {
        let still = reduceMotion
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                photo(still)
                VStack(alignment: .leading, spacing: 10) {
                    Text(LocalizedStringKey(Self.key(index, "title")))
                        .font(.display(32, relativeTo: .largeTitle)).tracking(-32 * 0.02)
                        .foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(LocalizedStringKey(Self.key(index, "body")))
                        .font(.ui(16, relativeTo: .body)).foregroundStyle(NirColor.dim2)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 2)
            }
            .padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    private func photo(_ still: Bool) -> some View {
        Color.clear
            .containerRelativeFrame(.vertical) { [big = typeSize.isAccessibilitySize] h, _ in big ? 150 : max(220, h - 215) }
            .overlay {
                Image(images[index])
                    .resizable().scaledToFill()
                    .scaleEffect(reduceMotion ? 1.0 : (active ? 1.2 : 1.12))
                    .animation(reduceMotion ? nil : .easeOut(duration: 7), value: active)
                    .scrollTransition(.interactive, axis: .horizontal) { c, phase in
                        c.offset(x: still ? 0 : phase.value * -26)
                    }
            }
            .overlay { if !typeSize.isAccessibilitySize { StoryChips(index: index, active: active) } }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

// MARK: - Chips over the photographs

/// The floating chips: they slide up and fade in a moment after their card arrives. They are drawings of what the app does, not data.
private struct StoryChips: View {
    let index: Int
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch index {
            case 0: chat
            case 1: checkin
            case 2: dose
            default: ask
            }
        }
        .padding(14)
    }

    private func slide(_ order: Int) -> some ViewModifier { Slide(active: active, order: order, reduce: reduceMotion) }

    // 1. A message from the doctor
    private var chat: some View {
        VStack { Spacer()
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "message.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.onField)
                    .frame(width: 32, height: 32).background(NirColor.mint, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Dr. Rao").font(.ui(12, .uiStrong, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                    Text("story.1.chip").font(.ui(14.5, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .chip().modifier(slide(0)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // 2. The QR badge and the checked in note
    private var checkin: some View {
        VStack {
            HStack { Spacer()
                Image(systemName: "qrcode").font(.system(size: 34, weight: .regular)).foregroundStyle(NirColor.ink)
                    .frame(width: 66, height: 66).background(NirColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
                    .modifier(slide(0))
            }
            Spacer()
            HStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(NirColor.onField)
                    .frame(width: 28, height: 28).background(NirColor.mint, in: Circle())
                Text("story.2.chip").font(.ui(14.5, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
            }
            .chip().modifier(slide(1)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // 3. A dose reminder
    private var dose: some View {
        VStack { Spacer()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "pills.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(NirColor.onField)
                        .frame(width: 32, height: 32).background(NirColor.rose, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("story.3.chip").font(.ui(12, .uiStrong, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                        HStack(spacing: 8) {
                            Text(verbatim: "8:00").font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                            Text(verbatim: "Metformin 500 mg").font(.ui(14.5, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                        }
                    }
                }
                Text("dose.taken").font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(NirColor.onField)
                    .padding(.horizontal, 16).frame(minHeight: 36).background(NirColor.mint, in: Capsule())
            }
            .chip().modifier(slide(0)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // 4. A question, and an answer with its source
    private var ask: some View {
        VStack(alignment: .trailing, spacing: 10) {
            Text("story.4.question").font(.ui(14.5, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.background)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(NirColor.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .modifier(slide(0))
            Spacer()
            HStack(spacing: 10) {
                MascotBadge(size: 26).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text("story.4.answer").font(.ui(14.5, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink)
                    HStack(spacing: 6) {
                        Text(verbatim: "[1]").font(.figure(12, relativeTo: .caption)).foregroundStyle(NirColor.ink)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(NirColor.mintSoft, in: Capsule())
                        Text("story.4.source").font(.ui(12.5, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
                    }
                }
            }
            .chip().modifier(slide(1)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Slides up 14pt and fades in, a beat after its card is the one on screen. Under Reduce Motion only the fade is kept.
private struct Slide: ViewModifier {
    let active: Bool
    let order: Int
    let reduce: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 1 : 0)
            .offset(y: active || reduce ? 0 : 14)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: reduce ? 0.2 : 0.45).delay(active ? 0.3 + Double(order) * 0.12 : 0), value: active)
    }
}

private extension View {
    /// A flat white chip: no shadow, a hairline edge.
    func chip() -> some View {
        padding(.horizontal, 12).padding(.vertical, 10)
            .background(NirColor.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1))
            .fixedSize(horizontal: false, vertical: true)
    }
}
