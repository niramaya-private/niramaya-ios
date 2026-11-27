import Foundation

/// Looks strings up in the language the person chose in Settings, not only the phone's language.
enum L {
    static var code: String {
        get { UserDefaults.standard.string(forKey: "lang") ?? "en" }
        set { UserDefaults.standard.set(newValue, forKey: "lang") }
    }

    private static func bundle(_ lang: String) -> Bundle {
        if let p = Bundle.main.path(forResource: lang, ofType: "lproj"), let b = Bundle(path: p) { return b }
        return Bundle.main
    }

    static func t(_ key: String, _ args: CVarArg...) -> String {
        var s = NSLocalizedString(key, tableName: nil, bundle: bundle(code), value: "\u{0}", comment: "")
        if s == "\u{0}" { s = NSLocalizedString(key, tableName: nil, bundle: bundle("en"), value: key, comment: "") }
        return args.isEmpty ? s : String(format: s, arguments: args)
    }

    /// A count with its own plural forms from the string catalogue ("1 medicine", "2 medicines"). The catalogue holds the
    /// one/other variants per language; the format is resolved with the chosen language's locale.
    static func plural(_ key: String, _ n: Int) -> String {
        var s = NSLocalizedString(key, tableName: nil, bundle: bundle(code), value: "\u{0}", comment: "")
        if s == "\u{0}" { s = NSLocalizedString(key, tableName: nil, bundle: bundle("en"), value: key, comment: "") }
        return String(format: s, locale: locale, n)
    }

    /// A string in a named language, for the English caption under translated text.
    static func t(_ key: String, lang: String) -> String {
        NSLocalizedString(key, tableName: nil, bundle: bundle(lang), value: key, comment: "")
    }

    static var locale: Locale { Locale(identifier: code) }

    /// A stable server error code becomes text in the person's language. Falls back to the server's message.
    static func error(_ code: String, fallback: String) -> String {
        let k = "error.\(code)"
        let s = t(k)
        return s == k ? fallback : s
    }
}
