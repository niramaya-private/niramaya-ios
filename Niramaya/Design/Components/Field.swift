import SwiftUI

/// A text field: label above in Geist 600 13.5, a 54pt surface capsule with a hairline
/// stroke that turns ink and thicker while focused (the sign-in field).
struct Field: View {
    var label: LocalizedStringKey
    @Binding var text: String
    var prompt: LocalizedStringKey?
    var mono = false
    var keyboard: UIKeyboardType = .default
    var error: LocalizedStringKey?
    var unit: String?
    var id: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.ui(13.5, .uiStrong, relativeTo: .footnote))
                .foregroundStyle(NirColor.ink)
                .accessibilityHidden(true)
            HStack(spacing: NirSpace.x8) {
                TextField("", text: $text, prompt: prompt.map { Text($0).foregroundStyle(NirColor.dim) })
                    .font(mono ? .figure(17) : .ui(17))
                    .foregroundStyle(NirColor.ink)
                    .tint(NirColor.ink)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
                    .autocorrectionDisabled(keyboard != .default)
                    .focused($focused)
                    .accessibilityLabel(Text(label))
                    .accessibilityIdentifier(id ?? "")
                if let unit { Text(verbatim: unit).font(.figure(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 52).contentShape(Rectangle()).onTapGesture { focused = true }
            .background(NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(focused ? NirColor.ink : NirColor.line, lineWidth: focused ? 2 : 1))
            if let error {
                Label { Text(error) } icon: { Image(systemName: "exclamationmark.circle.fill") }
                    .font(.ui(13.5, relativeTo: .footnote))
                    .foregroundStyle(NirColor.ink)
            }
        }
    }
}

/// A toggle row with title and optional hint.
struct ToggleRow: View {
    var title: LocalizedStringKey
    var hint: LocalizedStringKey?
    @Binding var isOn: Bool
    var locked = false

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.ui(15, .uiMedium)).foregroundStyle(NirColor.ink)
                if let hint { Text(hint).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
            }
        }
        .tint(NirColor.accent)
        .disabled(locked)
        .frame(minHeight: NirSpace.tapTarget)
        .onChange(of: isOn) { _, _ in Haptic.selection() }
    }
}
