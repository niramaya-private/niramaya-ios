import SwiftUI

struct CheckinSymptom: Codable, Hashable { var name: String; var severity: String? }
struct CheckinMedicine: Codable, Hashable { var name: String; var taken: Bool; var note: String? }
struct CheckinAnswers: Decodable, Hashable {
    let symptoms: [CheckinSymptom]?
    let durationText: String?
    let whatChanged: String?
    let questions: [String]?
    let medicinesTaken: [CheckinMedicine]?
}

/// What the patient sent before a visit. `status` is the API's; the doctor's brief is never sent to the patient.
struct Checkin: Decodable, Identifiable, Hashable {
    let id: String
    let appointmentId: String?
    let startsAt: Date?
    let status: String
    let answers: CheckinAnswers?
    let createdAt: Date?
}

private struct CheckinBody: Encodable {
    let appointment_id: String?
    let symptoms: [CheckinSymptom]
    let duration_text: String?
    let what_changed: String?
    let questions: [String]
    let medicines_taken: [CheckinMedicine]
}

/// The short form before a visit: symptoms, how long, what changed, questions, medicines. Sent as it is, to the doctor, who decides what it means.
struct CheckinSheet: View {
    let appointment: Appointment
    let existing: Checkin?
    var onSaved: () async -> Void = {}
    @Environment(DoseStore.self) private var doses
    @Environment(\.dismiss) private var dismiss

    @State private var symptoms: [CheckinSymptom] = []
    @State private var duration = ""
    @State private var changed = ""
    @State private var questions: [String] = []
    /// nil: not answered. A medicine the person did not answer is left out, never sent as "not taken".
    @State private var taken: [String: Bool] = [:]
    @State private var error: String?
    @State private var busy = false
    @State private var started = false

    private var meds: [Medication] { doses.meds.filter { $0.status == "active" } }
    private var cleanSymptoms: [CheckinSymptom] { symptoms.compactMap { s in let n = s.name.trimmingCharacters(in: .whitespaces); return n.isEmpty ? nil : CheckinSymptom(name: n, severity: s.severity) } }
    private var cleanQuestions: [String] { questions.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private var hasContent: Bool { !cleanSymptoms.isEmpty || !cleanQuestions.isEmpty || !changed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NirSheet(title: "checkin.title") {
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                NirGroup { FactRow(label: "appt.title", value: Fmt.weekdayDayMonth(appointment.startsAt) + ", " + Fmt.time(appointment.startsAt)) }
                NirGroup(header: "checkin.symptoms") {
                    ForEach(symptoms.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 8) {
                            Field(label: "checkin.symptom", text: Binding(get: { symptoms[i].name }, set: { symptoms[i].name = String($0.prefix(80)) }))
                            HStack(spacing: 6) {
                                ForEach(["mild", "moderate", "severe"], id: \.self) { sev in
                                    Button { Haptic.selection(); symptoms[i].severity = symptoms[i].severity == sev ? nil : sev } label: {
                                        Text(verbatim: L.t("checkin.sev.\(sev)")).font(.ui(13.5, .uiStrong)).frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(symptoms[i].severity == sev ? NirColor.onAccent : NirColor.ink)
                                            .background(symptoms[i].severity == sev ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(symptoms[i].severity == sev ? NirColor.ink : NirColor.line, lineWidth: 1))
                                    }.buttonStyle(.plain).accessibilityAddTraits(symptoms[i].severity == sev ? .isSelected : [])
                                }
                                Button { symptoms.remove(at: i) } label: { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(NirColor.dim2).accessibilityLabel(Text("common.remove"))
                            }
                        }.padding(.vertical, 12)
                    }
                    if symptoms.count < 12 { Button { symptoms.append(CheckinSymptom(name: "", severity: nil)) } label: { Label("checkin.add_symptom", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(NirColor.accent).accessibilityIdentifier("checkin-add-symptom") }
                }
                Field(label: "checkin.duration", text: $duration, id: "checkin-duration")
                MultilineField(label: "checkin.changed", text: $changed, limit: 600, minHeight: 72)
                NirGroup(header: "checkin.questions") {
                    ForEach(questions.indices, id: \.self) { i in
                        HStack(alignment: .bottom, spacing: 6) {
                            Field(label: "checkin.question", text: Binding(get: { questions[i] }, set: { questions[i] = String($0.prefix(200)) }))
                            Button { questions.remove(at: i) } label: { Image(systemName: "xmark").frame(width: 44, height: 52).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(NirColor.dim2).accessibilityLabel(Text("common.remove"))
                        }.padding(.vertical, 8)
                    }
                    if questions.count < 8 { Button { questions.append("") } label: { Label("checkin.add_question", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(NirColor.accent) }
                }
                if !meds.isEmpty {
                    NirGroup(header: "checkin.medicines") {
                        ForEach(meds) { m in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(verbatim: "\(m.name) \(m.doseText)").font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                                HStack(spacing: 6) {
                                    answerButton(m, true, "checkin.taken"); answerButton(m, false, "checkin.not_taken")
                                }
                            }.padding(.vertical, 12)
                        }
                    }
                }
                if let error { Notice(verbatim: error, severity: .info) }
                Button { Task { await send() } } label: { Text(existing == nil ? "checkin.submit" : "checkin.update").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).disabled(busy || !hasContent).accessibilityIdentifier("checkin-submit")
            }
        }
        .onAppear(perform: prefill)
    }

    private func answerButton(_ m: Medication, _ value: Bool, _ key: LocalizedStringKey) -> some View {
        let on = taken[m.name] == value
        return Button { Haptic.selection(); taken[m.name] = on ? nil : value } label: {
            Text(key).font(.ui(14, .uiStrong)).frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(on ? NirColor.onAccent : NirColor.ink)
                .background(on ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(on ? NirColor.ink : NirColor.line, lineWidth: 1))
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func prefill() {
        guard !started else { return }; started = true
        if let a = existing?.answers {
            symptoms = a.symptoms ?? []; duration = a.durationText ?? ""; changed = a.whatChanged ?? ""; questions = a.questions ?? []
            for m in a.medicinesTaken ?? [] { taken[m.name] = m.taken }
        }
    }

    private func send() async {
        busy = true; defer { busy = false }
        let d = duration.trimmingCharacters(in: .whitespaces), c = changed.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = CheckinBody(appointment_id: appointment.id, symptoms: cleanSymptoms, duration_text: d.isEmpty ? nil : String(d.prefix(120)), what_changed: c.isEmpty ? nil : c, questions: cleanQuestions,
                               medicines_taken: meds.compactMap { m in taken[m.name].map { CheckinMedicine(name: m.name, taken: $0, note: nil) } })
        do { let _: Checkin = try await APIClient.shared.post("/api/patients/me/checkins", body); Haptic.success(); await onSaved(); dismiss() }
        catch { self.error = error.careText }
    }
}
