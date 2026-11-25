import Foundation

/// Debug only: launch arguments let a script sign in and open a screen without typing.
/// `-open <screen>` names: today, medicines, medicine, ask, records, more, qr, appointments, privacy, health, healthdenied, safety, safetyinfo, visit, rx, rxpdf, settings, firstrun, emergency.
enum Launch {
    static func value(_ flag: String) -> String? {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: flag), i + 1 < a.count { return a[i + 1] }
        #endif
        return nil
    }
    static func has(_ flag: String) -> Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains(flag)
        #else
        return false
        #endif
    }
    static var open: String? { value("-open") }
}
