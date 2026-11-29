import Foundation

/// A person as the care endpoints print them: an id and a name that may be missing.
struct CarePerson: Decodable, Hashable { let id: String; let name: String? }

extension Error {
    /// A stable server code becomes text in the person's language. Anything else is the generic message.
    var careText: String {
        if let e = self as? APIError { return L.error(e.code, fallback: e.message.isEmpty ? L.t("error.generic") : e.message) }
        return L.t("error.generic")
    }
    var apiCode: String? { (self as? APIError)?.code }
}

enum Day {
    /// "2026-11-27" for a date in the phone's time zone.
    static func iso(_ d: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Config.tz
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// The latest day the API accepts for something that already happened. It checks against the UTC date, which is a day behind the phone's
    /// date for the first hours of every day in a time zone east of UTC (India until 05:30), so "today" would be refused as the future.
    static var latestGiven: Date {
        let off = Config.tz.secondsFromGMT()
        return off > 0 ? Date().addingTimeInterval(-Double(off)) : Date()
    }
    static func parse(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = Config.tz
        return f.date(from: s)
    }
    static func long(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).year().locale(L.locale)) }
    static func dateTime(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(L.locale)) }
}

/// Plain text a person or a doctor typed, made safe to show: control and bidirectional override characters removed.
func plainText(_ s: String?) -> String? { DoctorMessage.plain(s) }

/// A request body that is only text fields. Keys are the API's snake case names.
typealias Body = [String: String]

/// Upper-cases the first letter so joined labels read like the rest of the sentence-case UI.
func sentenceCase(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
