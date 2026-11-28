import Foundation

/// Debug only: launch arguments let a script sign in and open a screen without typing.
/// `-open <screen>` names: today, medicines, medicine, ask, records, more, qr, appointments, privacy, health, healthdenied, safety, safetyinfo, visit, rx, rxpdf, settings, emergency. Sign up: `-signup` opens the create account form, `-onbstep 1..6` forces an onboarding step, `-apidown` makes the profile fetch fail.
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
    /// `-onbauto about,body,...` presses those onboarding buttons by itself (the simulator here has no touch driver);
    /// `-onbdraft "name,age,sex,height,weight"` fills the fields. Both are debug only.
    static func auto(_ key: String) -> Bool { value("-onbauto")?.split(separator: ",").contains { $0 == key } ?? false }
    static var draft: [String]? { value("-onbdraft")?.components(separatedBy: ",") }
    static var open: String? { value("-open") }
}
