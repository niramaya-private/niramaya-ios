import SwiftUI

/// Text field with the 8 pt radius, 1 pt stroke and 56 pt height. Label sits above, never as a placeholder alone.
struct Field: View {
    var label: LocalizedStringKey
    @Binding var text: String
    var prompt: LocalizedStringKey?
    var mono = false
    var keyboard: UIKeyboardType = .default
    var error: LocalizedStringKey?
    var unit: String?
    var id: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.ui(15, .medium, relativeTo: .subheadline)).foregroundStyle(Color.muted)
            HStack {
                TextField("", text: $text, prompt: prompt.map { Text($0) })
                    .font(mono ? .data(17, .medium) : .bodyUI).keyboardType(keyboard).foregroundStyle(Color.ink)
                    .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences).autocorrectionDisabled(keyboard != .default)
                    .accessibilityLabel(Text(label))
                    .if(id != nil) { $0.accessibilityIdentifier(id!) }
                if let unit { Text(verbatim: unit).font(.data(15, relativeTo: .subheadline)).foregroundStyle(Color.muted) }
            }
            .padding(.horizontal, Space.m).frame(minHeight: Space.rowMin)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.input))
            .overlay(RoundedRectangle(cornerRadius: Radius.input).strokeBorder(error == nil ? Color.line : Color.stop, lineWidth: error == nil ? 1 : 1.5))
            if let error { Label { Text(error) } icon: { Image(systemName: "exclamationmark.triangle.fill") }.font(.ui(13, .medium, relativeTo: .footnote)).foregroundStyle(Color.stop) }
        }
    }
}

/// Segmented control that reflows to a vertical list at accessibility sizes. Fires the selection haptic.
struct Segments<T: Hashable>: View {
    let options: [(T, LocalizedStringKey)]
    @Binding var selection: T
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        Group {
            if size.isAccessibilitySize {
                VStack(spacing: 6) { ForEach(options.indices, id: \.self) { segment($0) } }
            } else {
                HStack(spacing: 4) { ForEach(options.indices, id: \.self) { segment($0) } }
                    .padding(4).background(Color.wash, in: RoundedRectangle(cornerRadius: Radius.card))
            }
        }
    }
    private func segment(_ i: Int) -> some View {
        let on = options[i].0 == selection
        return Button { if !on { Haptic.selection(); selection = options[i].0 } } label: {
            Text(options[i].1).font(.ui(14, on ? .semibold : .medium, relativeTo: .subheadline)).multilineTextAlignment(.center).lineLimit(size.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.75)
                .foregroundStyle(on ? Color.ink : Color.muted).frame(maxWidth: .infinity, minHeight: Space.target).padding(.horizontal, 4)
                .background(on ? Color.surface : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? Color.line : .clear))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A toggle row with title and optional hint, 56 pt tall.
struct ToggleRow: View {
    var title: LocalizedStringKey
    var hint: LocalizedStringKey?
    @Binding var isOn: Bool
    var locked = false
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.bodyUI).foregroundStyle(Color.ink)
                if let hint { Text(hint).font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted) }
            }
        }
        .tint(.accent).disabled(locked).frame(minHeight: Space.rowMin)
        .onChange(of: isOn) { _, _ in Haptic.selection() }
    }
}
