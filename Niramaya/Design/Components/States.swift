import SwiftUI

/// A static loading placeholder. A skeleton never loops.
struct Skeleton: View {
    var width: CGFloat?
    var height: CGFloat = 14

    var body: some View {
        Capsule()
            .fill(NirColor.wash)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .accessibilityHidden(true)
    }
}

/// Honest empty state: what is missing, one sentence, one action. Never a sample row.
struct EmptyState<Action: View>: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey?
    /// An optional SF Symbol in dim ink. No mascot, no illustration.
    var symbol: String?
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: NirSpace.x12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 22, weight: .regular)).foregroundStyle(NirColor.dim)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.nir(.uiStrong, size: 17, relativeTo: .headline))
                .foregroundStyle(NirColor.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let message {
                Text(message)
                    .font(.nir(.ui, size: 14, relativeTo: .subheadline))
                    .foregroundStyle(NirColor.dim2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            action
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, NirSpace.x32)
        .padding(.horizontal, NirSpace.x14)
    }
}

extension EmptyState where Action == EmptyView {
    init(_ title: LocalizedStringKey, message: LocalizedStringKey? = nil) {
        self.init(title: title, message: message, symbol: nil) { EmptyView() }
    }
    init(_ title: LocalizedStringKey, message: LocalizedStringKey? = nil, symbol: String) {
        self.init(title: title, message: message, symbol: symbol) { EmptyView() }
    }
}

/// What happened, and that nothing was lost. The ink ring marks it as a notice.
/// Red and amber on the mark mean clinical severity and nothing else.
struct Notice: View {
    var severity: Severity = .info
    var text: Text
    var retry: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: NirSpace.x12) {
            mark
            text
                .nirType(NirType.caption)
                .foregroundStyle(NirColor.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let retry {
                Button("common.retry") { retry() }
                    .buttonStyle(.kitQuiet)
            }
        }
        .padding(NirSpace.x14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.notice, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: NirRadius.notice, style: .continuous)
                .strokeBorder(severity == .stop ? NirColor.alert : NirColor.ink, lineWidth: NirStroke.panel)
        )
        .accessibilityElement(children: .combine)
    }

    private var mark: some View {
        ZStack {
            Circle().fill(severity.markFill)
            Circle().strokeBorder(severity == .stop ? NirColor.alert : NirColor.ink, lineWidth: NirStroke.panel)
            Image(systemName: severity.mark)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(severity == .stop ? NirColor.background : (severity.markFill == .clear ? NirColor.ink : NirColor.onField))
        }
        .frame(width: NirSpace.x22, height: NirSpace.x22)
        .padding(.top, NirSpace.x2)
        .accessibilityHidden(true)
    }
}

extension Notice {
    init(_ key: LocalizedStringKey, severity: Severity = .info) { self.init(severity: severity, text: Text(key)) }
    init(verbatim: String, severity: Severity = .info, retry: (() -> Void)? = nil) { self.init(severity: severity, text: Text(verbatim: verbatim), retry: retry) }
}
