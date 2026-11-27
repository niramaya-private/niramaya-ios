import Foundation

enum Config {
    /// Set by the API_BASE_URL build setting (project.yml). A different server means a different build, not a text box.
    static var baseURL: URL {
        #if DEBUG
        if let o = ProcessInfo.processInfo.environment["NIRAMAYA_API"], let u = URL(string: o) { return u }
        #endif
        // No invented fallback: a build without API_BASE_URL is a broken build and says so at the first request.
        guard let s = Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL") as? String, let u = URL(string: s), u.host != nil else {
            preconditionFailure("API_BASE_URL is not set for this build")
        }
        return u
    }
    static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("hi", "हिन्दी"), ("ml", "മലയാളം"), ("ta", "தமிழ்"), ("te", "తెలుగు"), ("kn", "ಕನ್ನಡ"), ("bn", "বাংলা"), ("mr", "मराठी"),
    ]
    /// The phone's own time zone: day boundaries for doses and appointments follow where the person is.
    static var tz: TimeZone { .current }
}
