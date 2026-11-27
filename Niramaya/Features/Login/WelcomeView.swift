import SwiftUI

/// The first screen of the app, and the one you come back to after signing out: four plain cards you swipe through, each
/// naming one part of the app. No photographs, no invented content, no explanatory paragraphs: type only. The last card holds Create account and I already have an account.
/// Skip jumps to the last card. The language menu sits top right.
struct WelcomeView: View {
    let onFinished: (AuthMode) -> Void
    var startPage = 0

    @State private var page: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("lang") private var lang = "en"

    static let count = 4
    private var current: Int { page ?? 0 }
    private var last: Bool { current == Self.count - 1 }
    private var langName: String { Config.languages.first { $0.code == lang }?.name ?? lang }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            progress
            pager
            controls
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(NirColor.background.ignoresSafeArea())
        .onAppear {
            page = min(max(Int(Launch.value("-welcomepage") ?? "") ?? startPage, 0), Self.count - 1)
        }
        .onChange(of: page) { _, new in if new != nil { Haptic.selection() } }
    }

    // MARK: top

    private var topBar: some View {
        HStack(spacing: 8) {
            NirBrandMark(size: 22).padding(.leading, 4)
            Spacer()
            LanguageMenu(lang: $lang, name: langName)
        }
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 6)
        .frame(minHeight: 48)
    }

    /// Four hairline segments: the card you are on and the ones behind you are ink.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<Self.count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(i <= current ? NirColor.ink : NirColor.line)
                    .frame(height: 3)
            }
        }
        .padding(.horizontal, 24).padding(.top, 8)
        .animation(reduceMotion ? nil : .easeOut(duration: NirMotion.Duration.quick), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L.t("welcome.page", current + 1, Self.count)))
    }

    // MARK: cards

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<Self.count, id: \.self) { i in
                    IntroCard(index: i)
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
        VStack(spacing: 12) {
            VStack(spacing: 8) {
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
            .frame(minHeight: 108)
            .animation(nil, value: last)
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
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("login.language"))
        .accessibilityIdentifier("language-menu")
    }
}

// MARK: - One card

/// A title and three short labels about the feature as an open ruled list. The list sits at the bottom of the
/// card so the title is the first thing read. At accessibility text sizes the card scrolls.
private struct IntroCard: View {
    let index: Int

    private static let symbols: [[String]] = [
        ["envelope", "doc.text", "calendar"],
        ["hand.raised", "timer", "list.bullet.rectangle"],
        ["clock", "bell", "doc.plaintext"],
        ["text.quote", "pencil.and.list.clipboard", "mic"],
    ]

    private func key(_ part: String) -> LocalizedStringKey { LocalizedStringKey("intro." + String(index + 1) + "." + part) }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(key("title"))
                        .authTitle(36)
                        .foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 28)
                    Spacer(minLength: 32)
                    VStack(spacing: 0) {
                        KitHairline()
                        ForEach(0..<3, id: \.self) { n in
                            HStack(spacing: 14) {
                                Image(systemName: Self.symbols[index][n])
                                    .font(.system(size: 17, weight: .regular)).foregroundStyle(NirColor.dim2)
                                    .frame(width: 24).accessibilityHidden(true)
                                Text(key("p" + String(n + 1)))
                                    .font(.ui(16, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 14).frame(minHeight: 52)
                            .accessibilityElement(children: .combine)
                            KitHairline()
                        }
                    }
                    .padding(.bottom, 12)
                }
                .padding(.horizontal, 24)
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
    }
}

/// The title style of the launch and sign in screens: system bold, tight tracking for Latin text only. Indic scripts keep their
/// natural spacing, because negative tracking collides their joined letters and vowel signs.
private struct AuthTitle: ViewModifier {
    let size: CGFloat
    @AppStorage("lang") private var lang = "en"
    func body(content: Content) -> some View {
        content.font(.display(size, relativeTo: .largeTitle)).tracking(lang == "en" ? -size * 0.02 : 0)
    }
}

extension View {
    func authTitle(_ size: CGFloat) -> some View { modifier(AuthTitle(size: size)) }
}
