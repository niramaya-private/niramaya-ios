import SwiftUI

/// One label and one value in a grouped list. A nil or empty value is a dash and reads as Unknown.
struct FactRow: View {
    let label: LocalizedStringKey
    let value: String?
    var mono = false
    var body: some View {
        AdaptiveStack(spacing: 12, alignment: .firstTextBaseline) {
            Text(label).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
            Spacer(minLength: 12)
            if let value, !value.isEmpty {
                Text(verbatim: value).font(mono ? .figure(15, relativeTo: .subheadline) : .ui(15, .uiMedium, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).multilineTextAlignment(.trailing)
            } else {
                Text(verbatim: "\u{2013}").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim).accessibilityLabel(Text("state.unknown"))
            }
        }
        .padding(.vertical, 12).frame(minHeight: 48).accessibilityElement(children: .combine)
    }
}

extension Fmt {
    /// "2026-11-27" from the API, as a date in the person's language. Nil when it is not a date.
    static func isoDay(_ s: String?) -> String? {
        guard let s else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = Config.tz
        return f.date(from: s).map { $0.formatted(.dateTime.day().month(.abbreviated).year().locale(L.locale)) }
    }
}
