import Foundation

struct TokenPair: Decodable { let accessToken: String; let refreshToken: String; let user: User? }
struct User: Decodable, Equatable { let id: String; let identifier: String; let role: String; let name: String?; let preferredLanguage: String }
struct OtpSent: Decodable { let sent: Bool; let expiresIn: Int; let resendAfter: Int; let devCode: String? }
struct Patient: Decodable { let id: String; let name: String?; let dateOfBirth: String?; let sex: String?; let bloodGroup: String? }

struct Dose: Decodable, Identifiable {
    let medicationId: String; let name: String; let doseText: String; let scheduledAt: Date; let status: String
    var id: String { medicationId + scheduledAt.description }
}
struct Medication: Decodable, Identifiable, Hashable { let id: String; let name: String; let doseText: String; let times: [String]; let status: String; let source: String; let instructions: String?; let startDate: String?; let endDate: String? }
struct Allergy: Decodable, Identifiable { let id: String; let substance: String; let reaction: String?; let severity: String? }
struct Condition: Decodable, Identifiable { let id: String; let name: String; let status: String }
struct Lab: Decodable, Identifiable { let id: String; let analyte: String; let value: Double; let unit: String?; let refLow: Double?; let refHigh: Double?; let flag: String; let status: String }
struct VitalReading: Decodable { let value: Double; let value2: Double?; let flag: String; let measuredAt: Date }
struct VitalSummary: Decodable, Identifiable { let type: String; let unit: String; let latest: VitalReading; let readings7d: Int; let avg7d: Double; let abnormal7d: Int; var id: String { type } }
struct Doc: Decodable, Identifiable { let id: String; let filename: String; let status: String; let note: String? }
struct RxItem: Decodable, Identifiable, Hashable { let id: String; let name: String; let doseText: String?; let times: [String]; let durationDays: Int?; let action: String }
struct Rx: Decodable, Identifiable, Hashable { let id: String; let number: String?; let status: String; let language: String; let items: [RxItem]; let followUpDays: Int?; let signedAt: Date? }
struct CareItem: Decodable, Identifiable { let id: String; let kind: String; let text: String; let status: String; let dueOn: Date? }
struct CarePlan: Decodable { let items: [CareItem]; let open: Int }
struct SharePath: Decodable { let path: String; let expiresAt: Date }
struct Doctor: Decodable, Identifiable { let id: String; let name: String? }
struct Slot: Decodable, Identifiable { let startsAt: Date; let available: Bool; var id: Date { startsAt } }
struct Appointment: Decodable, Identifiable {
    let id: String; let startsAt: Date; let status: String; let reason: String?; let doctor: String?
    let doctorId: String?
    /// pending, confirmed or declined: the doctor answers an app booking. The desk and older rows are confirmed.
    let confirmation: String?
    let declineNote: String?
    let rescheduledFrom: Date?
    /// The API's own word for the state (Requested, Confirmed, Declined, Rescheduled, Cancelled, Completed) and its text key. Older servers send neither.
    let displayStatus: String?
    let displayKey: String?
    /// The API keeps `status: "booked"` and says separately that the desk device checked the patient in.
    let checkedIn: Bool?
    var isCheckedIn: Bool { checkedIn == true }
    /// The state as a tag: the API's display word when it sent one, else the older confirmation field.
    var tag: (key: String, style: StatusTag.Style) {
        if let w = displayStatus?.lowercased(), ["requested", "confirmed", "declined", "rescheduled", "cancelled", "completed"].contains(w) {
            let style: StatusTag.Style = (w == "confirmed") ? .solid : (w == "declined" ? .outline : ((w == "requested" || w == "rescheduled") ? .dashed : .quiet))
            return ("appt.disp.\(w)", style)
        }
        switch confirmation {
        case "pending": return ("appt.pending", .dashed)
        case "confirmed": return ("appt.confirmed", .solid)
        case "declined": return ("appt.declined", .outline)
        default: return ("state.unknown", .quiet)
        }
    }
    /// Still ahead of the patient: booked and not yet past, or checked in today (the visit is happening now).
    var isUpcoming: Bool { status == "booked" && (startsAt > Date() || (isCheckedIn && Calendar.current.isDateInToday(startsAt))) }
}
struct QRCode: Decodable { let qrString: String; let scanBefore: Date; let scopes: [String]; let accessMinutes: Int }
struct Grant: Decodable, Identifiable { let id: String; let scopes: [String]; let expiresAt: Date; let granteeName: String?; let active: Bool; let source: String? }
struct Cite: Decodable { let sourceType: String; let sourceId: String; let text: String }
struct Sentence: Decodable, Identifiable { let text: String; let cites: [String]; var id: String { text } }
struct AskResult: Decodable {
    let outcome: String?; let sentences: [Sentence]; let citations: [String: Cite]; let message: String?; let code: String?; let engine: String?; let disclaimer: String?; let trimmed: Bool?
}
struct VoiceResult: Decodable { let transcript: String; let answer: AskResult; let spokenText: String; let audioWavBase64: String?; let audioError: String? }
struct BatchResult: Decodable { let received: Int; let inserted: Int; let duplicates: Int; let updated: Int? }

struct PatientFlag: Decodable, Identifiable, Equatable {
    let id: String; let procedure: String; let question: String; let questionLocal: String?; let language: String; let createdAt: Date
}
struct FlagAnswer: Decodable { let id: String; let answer: String }
struct BodyArea: Decodable, Identifiable { let id: String; let area: String; let side: String?; let status: String; let note: String?; let source: String; let confirmed: Bool; let notedAt: Date }
struct VisitSummary: Decodable, Identifiable, Hashable {
    let id: String; let number: String?; let language: String; let lines: [String]; let linesEnglish: [String]?; let machineTranslated: Bool; let medicines: [VisitMed]?; let createdAt: Date
}
struct VisitMed: Decodable, Hashable { let name: String?; let dose: String?; let doseText: String?; let times: [String]?; let days: Int? }
struct VitalRow: Decodable, Identifiable { let id: String; let type: String; let value: Double; let value2: Double?; let unit: String?; let measuredAt: Date; let source: String?; let flag: String? }
