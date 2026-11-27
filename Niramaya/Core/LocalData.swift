import Foundation
import UserNotifications

/// Everything this phone keeps about a signed in person. Signing out (or a session that cannot be renewed)
/// wipes all of it, so the next person who opens the app, or the same person on the welcome cards, sees nothing of it.
enum LocalData {
    /// Disk caches and queues: doses, the unsent dose queue, the Health sync clock, the finished sign up marker and every
    /// reminder this app scheduled. Preferences that are not about a person (language, reminders switch) stay.
    static func wipe() async {
        let d = UserDefaults.standard
        for key in ["doseQueue", "dosesCache", "dosesCachedAt", "lastHealthSync"] { d.removeObject(forKey: key) }
        for key in d.dictionaryRepresentation().keys where key.hasPrefix("onboardingDone.") { d.removeObject(forKey: key) }
        AskHistory.wipe()
        EmergencyCache.wipe()
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        try? await center.setBadgeCount(0)
    }
}

extension DoseStore {
    /// Forget today's doses, the week, the medicine list and anything waiting to be sent.
    func wipe() {
        today = []; week = []; meds = []; error = nil; loaded = false
        optimistic = [:]; snoozeMinutes = [:]; queue = []; cachedAt = nil
    }
}

extension AppState {
    /// Back to a clean slate: first tab, nothing open, no flags, no Health sync time.
    func wipe() {
        tab = 0; showAsk = false; showShare = false; showSafetyNotice = false
        emergency = nil; askPrefill = nil; flags = []; lastHealthSync = nil
    }
}

extension HealthSyncCenter {
    /// What the last Apple Health sync said, for the person who just left.
    func wipe() {
        lastReport = nil; lastSample = [:]; statusLoaded = false
    }
}
