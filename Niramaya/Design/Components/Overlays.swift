import SwiftUI

/// The content of a bottom sheet: title in the display face, a hairline close button,
/// cream ground. Present with `.sheet`; the system supplies the rise.
struct NirSheet<Content: View>: View {
    let title: LocalizedStringKey
    var detents: Set<PresentationDetent> = [.large]
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NirSpace.x18) {
                HStack(alignment: .firstTextBaseline, spacing: NirSpace.x14) {
                    Text(title)
                        .nirType(NirType.h2)
                        .foregroundStyle(NirColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(NirColor.ink)
                            .frame(width: NirSpace.chip, height: NirSpace.chip)
                            .background(NirColor.wash, in: Circle())
                            .nirTapTarget()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("common.close"))
                }
                content
            }
            .padding(.horizontal, KitLayout.gutter)
            .padding(.top, NirSpace.x26)
            .padding(.bottom, NirSpace.x32)
        }
        .scrollIndicators(.hidden)
        .presentationDetents(detents)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .presentationBackground(.regularMaterial)
    }
}

/// A flat ink capsule with an optional Undo in the hero pink.
struct Toast: View {
    let message: String
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: NirSpace.x14) {
            Text(verbatim: message)
                .nirType(NirType.caption)
                .foregroundStyle(NirColor.background)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) { Text(actionTitle) }
                    .nirType(NirType.strong(NirType.caption))
                    .foregroundStyle(NirColor.pink)
                    .buttonStyle(.plain)
                    .nirTapTarget()
            }
        }
        .padding(.horizontal, NirSpace.x18)
        .padding(.vertical, NirSpace.x12)
        .frame(minHeight: NirSpace.tapTarget)
        .background(NirColor.ink, in: Capsule())
        .accessibilityElement(children: .contain)
    }
}
