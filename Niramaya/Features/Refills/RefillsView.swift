import SwiftUI

/// Every refill request: a status tag, the doctor's note when it was declined, Cancel while it is still waiting.
struct RefillsView: View {
    @State private var vm = RefillsVM()
    @State private var confirm: RefillRequest?

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle("refill.title", meta: vm.openCount > 0 ? L.plural("refill.open_count", vm.openCount) : nil)
            if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
            if !vm.loaded { SkeletonList(rows: 3) }
            else if vm.items.isEmpty && vm.error == nil { NirGroup { EmptyState("refill.empty").padding(.vertical, 8) } }
            else if !vm.items.isEmpty {
                NirGroup {
                    ForEach(vm.items) { r in row(r) }
                }
            }
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .task { await vm.load() }
        .refreshable { await vm.load() }
        .onRealtime { e in switch e { case .notification, .refillUpdate, .resync: await vm.load(); default: break } }
        .confirmationDialog(Text("refill.cancel.confirm"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button("refill.cancel", role: .destructive) { if let r = confirm { Task { await vm.cancel(r) } } }
            Button("common.cancel", role: .cancel) {}
        }
    }

    private func row(_ r: RefillRequest) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack(spacing: 8, alignment: .firstTextBaseline) {
                Text(verbatim: [r.medicine.name, r.medicine.doseText].compactMap { $0 }.joined(separator: " ")).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                StatusTag(verbatim: r.statusText, r.tagStyle)
            }
            Text(verbatim: [r.doctor?.name, Day.dateTime(r.createdAt)].compactMap { $0 }.joined(separator: " \u{00B7} ")).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            if let reason = plainText(r.reason), !reason.isEmpty { Text(verbatim: reason).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true) }
            if let note = plainText(r.doctorNote), !note.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("refill.doctor_note").font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    Text(verbatim: note).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            if let renewal = r.renewal, let s = renewal.status {
                Text(verbatim: L.t(renewal.statusKey ?? "care.renewal.\(s)") + (renewal.number.map { " \u{00B7} \($0)" } ?? "")).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
            }
            if r.isOpen {
                Button { confirm = r } label: { Text("refill.cancel").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.alert).disabled(vm.busy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }
}

/// Ask for a refill of one medicine. The reason is optional. When more than one doctor treats the person, the doctor is asked for.
struct RefillRequestSheet: View {
    let med: Medication
    var onDone: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var vm = RefillsVM()
    @State private var reason = ""
    @State private var doctors: [ThreadSummary] = []
    @State private var doctorId: String?
    @State private var error: String?

    private var needsDoctor: Bool { doctors.count > 1 }

    var body: some View {
        NirSheet(title: "refill.sheet.title") {
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                NirGroup { FactRow(label: "meds.dose", value: [med.name, med.doseText].joined(separator: " ")) }
                if needsDoctor {
                    NirGroup(header: "appt.doctor") {
                        ForEach(doctors) { d in
                            Button { Haptic.selection(); doctorId = d.doctor.id } label: {
                                Row(title: Text(verbatim: d.doctor.name ?? "\u{2013}")) { Image(systemName: doctorId == d.doctor.id ? "checkmark" : "circle").foregroundStyle(doctorId == d.doctor.id ? NirColor.accent : NirColor.line) }
                            }.buttonStyle(.plain).accessibilityAddTraits(doctorId == d.doctor.id ? .isSelected : [])
                        }
                    }
                }
                MultilineField(label: "refill.reason", text: $reason, limit: 300, minHeight: 72)
                if let error { Notice(verbatim: error, severity: .info) }
                Button { Task { await send() } } label: { Text("refill.send").frame(maxWidth: .infinity) }
                    .buttonStyle(.kit(.primary, fullWidth: true)).disabled(vm.busy || (needsDoctor && doctorId == nil))
            }
        }
        .task { doctors = (try? await APIClient.shared.get("/api/patients/me/threads", as: [ThreadSummary].self)) ?? [] }
    }

    private func send() async {
        do { try await vm.request(medicationId: med.id, doctorId: needsDoctor ? doctorId : nil, reason: reason); onDone(); dismiss() }
        catch { self.error = error.careText }
    }
}
