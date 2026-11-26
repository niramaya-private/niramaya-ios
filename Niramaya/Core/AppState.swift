import SwiftUI
import Observation
import Network

/// State shared by several tabs: selected tab, connectivity, pending safety questions, share sheet, Ask hand-off.
@Observable @MainActor
final class AppState {
    var tab = Int(Launch.value("-tab") ?? (Launch.open?.hasPrefix("message") == true ? "4" : "0")) ?? 0
    /// Set to push the Messages screen on More. More clears it once it has pushed.
    var openMessages = false
    var offline = Launch.value("-state") == "offline"
    var offlineSince: Date?
    var flags: [PatientFlag] = []
    var showSafetyNotice = false
    var showShare = false
    var emergency: EmergencyInfo?
    var askPrefill: String?
    var firstRunDone: Bool = UserDefaults.standard.bool(forKey: "firstRunDone") && !Launch.has("-firstrun")
    var lastHealthSync: Date? = UserDefaults.standard.object(forKey: "lastHealthSync") as? Date
    private let monitor = NWPathMonitor()

    init() {
        if Launch.has("-skipfirstrun") { UserDefaults.standard.set(true, forKey: "firstRunDone"); firstRunDone = true }
        if Launch.has("-resetfirstrun") { UserDefaults.standard.removeObject(forKey: "firstRunDone"); firstRunDone = false }
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self, Launch.value("-state") != "offline" else { return }
                let off = path.status != .satisfied
                if off && !self.offline { self.offlineSince = Date() }
                self.offline = off
            }
        }
        monitor.start(queue: DispatchQueue(label: "net"))
        if offline { offlineSince = Date().addingTimeInterval(-240) }
    }

    func showMessages() { tab = 4; openMessages = true }

    func finishFirstRun() {
        UserDefaults.standard.set(true, forKey: "firstRunDone")
        withAnimation(NirMotion.standard()) { firstRunDone = true }
    }

    func loadFlags() async {
        guard !offline else { return }
        #if DEBUG
        if Launch.has("-fakeflags") {
            let hi = Launch.value("-lang") == "hi"
            flags = [PatientFlag(id: "debug-1", procedure: "Knee arthroscopy", question: "You told us you are allergic to latex. Is that right?", questionLocal: hi ? "आपने बताया था कि आपको लेटेक्स से एलर्जी है। क्या यह सही है?" : nil, language: hi ? "hi" : "en", createdAt: Date()),
                     PatientFlag(id: "debug-2", procedure: "Knee arthroscopy", question: "Our records say you take Aspirin 75 mg in the morning. Do you still take it?", questionLocal: hi ? "हमारे रिकॉर्ड में आप सुबह एस्पिरिन 75 मिग्रा लेते हैं। क्या आप अब भी लेते हैं?" : nil, language: hi ? "hi" : "en", createdAt: Date())]
            if Launch.open == "safety" && !didAutoOpen { didAutoOpen = true; showSafetyNotice = true }
            return
        }
        #endif
        let f = (try? await APIClient.shared.get("/api/patients/me/pending-flags", as: [PatientFlag].self)) ?? flags
        flags = f
        if Launch.open == "safety" && !flags.isEmpty && !didAutoOpen { didAutoOpen = true; showSafetyNotice = true }
    }
    private var didAutoOpen = false

    func noteSynced() {
        let d = Date()
        UserDefaults.standard.set(d, forKey: "lastHealthSync")
        lastHealthSync = d
    }

    /// Emergency words are decided by the API (outcome "emergency"). The client only shows the screen.
    func raiseEmergency(_ said: String, selfHarm: Bool) { emergency = EmergencyInfo(said: said, selfHarm: selfHarm) }
}

struct EmergencyInfo: Identifiable { let id = UUID(); let said: String; let selfHarm: Bool }

enum Fmt {
    static func time(_ d: Date) -> String { d.formatted(.dateTime.hour().minute().locale(L.locale)) }
    static func dayMonth(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).locale(L.locale)) }
    static func weekdayDayMonth(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(L.locale)) }
    static func ago(_ d: Date) -> String {
        let m = max(0, Int(Date().timeIntervalSince(d) / 60))
        if m < 1 { return L.t("time.just_now") }
        if m < 60 { return L.t("time.min_ago", m) }
        if m < 60 * 24 { return L.t("time.hours_ago", m / 60) }
        return L.t("time.days_ago", m / 1440)
    }
}
