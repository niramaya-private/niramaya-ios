import Foundation

enum Config {
    /// Set by the API_BASE_URL build setting (project.yml). A different server means a different build, not a text box.
    static var baseURL: URL {
        #if DEBUG
        if let o = ProcessInfo.processInfo.environment["NIRAMAYA_API"], let u = URL(string: o) { return u }
        #endif
        let s = (Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL") as? String) ?? "http://localhost:8000"
        return URL(string: s) ?? URL(string: "http://localhost:8000")!
    }
    static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("hi", "हिन्दी"), ("ml", "മലയാളം"), ("ta", "தமிழ்"), ("te", "తెలుగు"), ("kn", "ಕನ್ನಡ"), ("bn", "বাংলা"), ("mr", "मराठी"),
    ]
    static let tz = TimeZone(identifier: "Asia/Kolkata")!
}
