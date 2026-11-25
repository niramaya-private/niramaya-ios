import SwiftUI

extension Color {
    static let neem = Color(red: 0.184, green: 0.490, blue: 0.310)
    static let neemDark = Color(red: 0.145, green: 0.400, blue: 0.251)
    static let neemSoft = Color(red: 0.941, green: 0.973, blue: 0.949)
    static let ink = Color(red: 0.09, green: 0.125, blue: 0.106)
    static let muted = Color(red: 0.357, green: 0.416, blue: 0.384)
    static let line = Color(red: 0.859, green: 0.890, blue: 0.871)
    static let draft = Color(red: 0.706, green: 0.325, blue: 0.035)
    static let draftBg = Color(red: 0.996, green: 0.953, blue: 0.780)
    static let danger = Color(red: 0.725, green: 0.110, blue: 0.110)
    static let dangerBg = Color(red: 0.996, green: 0.886, blue: 0.886)
}

struct Card<Content: View>: View {
    var title: LocalizedStringKey?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.headline).foregroundStyle(Color.ink) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.line))
    }
}

struct Badge: View {
    enum Tone { case neutral, ok, draft, danger, unknown }
    let text: String
    var tone: Tone = .neutral
    var body: some View {
        Text(text).font(.caption.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(bg, in: Capsule()).foregroundStyle(fg)
    }
    private var bg: Color { switch tone { case .neutral: .neemSoft; case .ok: Color.neem.opacity(0.15); case .draft: .draftBg; case .danger: .dangerBg; case .unknown: Color.gray.opacity(0.15) } }
    private var fg: Color { switch tone { case .neutral, .ok: .neemDark; case .draft: .draft; case .danger: .danger; case .unknown: .muted } }
}

struct ErrorBanner: View {
    let message: String
    var retry: (() -> Void)?
    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message).font(.subheadline)
            Spacer()
            if let retry { Button(L.t("common.retry"), action: retry).font(.subheadline.bold()) }
        }
        .padding(12).foregroundStyle(Color.danger).background(Color.dangerBg, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(Color.neem.opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4), in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(.white)
    }
}

struct ScreenScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView { VStack(spacing: 14) { content }.padding(16) }.background(Color(.systemGroupedBackground))
    }
}

/// Decision support only. Shown wherever a machine produced something.
struct StateBadge: View {
    let state: String
    var body: some View {
        switch state {
        case "confirmed": Badge(text: L.t("state.confirmed"), tone: .ok)
        case "draft": Badge(text: L.t("state.draft"), tone: .draft)
        default: Badge(text: L.t("state.unknown"), tone: .unknown)
        }
    }
}
