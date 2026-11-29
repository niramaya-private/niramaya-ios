import SwiftUI

/// Free times for one doctor, one day at a time. The API lists only the times that can still be booked.
@Observable @MainActor
final class SlotsModel {
    var dayOffset = 1
    var slots: [Slot] = []
    var loaded = false
    var error: String?

    var day: Date { Calendar.current.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date() }

    func load(doctorId: String?) async {
        guard let doctorId else { slots = []; loaded = true; return }
        do { slots = try await APIClient.shared.get("/api/doctors/\(doctorId)/slots?date=\(Day.iso(day))&available_only=true", as: [Slot].self).filter(\.available); error = nil }
        catch { self.error = error.careText; slots = [] }
        loaded = true
    }
}

@Observable @MainActor
final class ApptVM {
    var mine: [Appointment] = []
    var doctors: [Doctor] = []
    var checkins: [Checkin] = []
    var doctor: Doctor?
    let slots = SlotsModel()
    var reason = ""
    var error: String?
    var busy = false
    var hidden: Set<String> = []

    static func text(_ e: Error) -> String { e.careText }

    func load() async {
        do {
            mine = try await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)
            doctors = try await APIClient.shared.get("/api/doctors", as: [Doctor].self)
            if doctor == nil { doctor = doctors.first }
            error = nil
        } catch { if Task.isCancelled { return }; self.error = error.careText }
        checkins = (try? await APIClient.shared.get("/api/patients/me/checkins", as: [Checkin].self)) ?? checkins
        await slots.load(doctorId: doctor?.id)
    }

    func checkin(for a: Appointment) -> Checkin? { checkins.first { $0.appointmentId == a.id } }

    func book(_ s: Slot) async {
        guard let d = doctor else { return }
        busy = true; defer { busy = false }
        do {
            try await APIClient.shared.fire("POST", "/api/appointments", body: ["doctor_id": d.id, "starts_at": JSON.iso(s.startsAt), "reason": reason.isEmpty ? "-" : reason])
            Haptic.success(); reason = ""; await load()
        } catch { self.error = error.careText; await slots.load(doctorId: d.id) }
    }

    func reschedule(_ a: Appointment, to s: Slot) async throws {
        busy = true; defer { busy = false }
        try await APIClient.shared.fire("POST", "/api/appointments/\(a.id)/reschedule", body: ["starts_at": JSON.iso(s.startsAt)])
        Haptic.success(); await load()
    }

    func cancel(_ a: Appointment) async {
        do { try await APIClient.shared.fire("DELETE", "/api/appointments/\(a.id)", body: Optional<Empty>.none); await load(); hidden.remove(a.id) } catch { hidden.remove(a.id); self.error = error.careText }
    }
}

/// The day strip and the free times under it. Used to book and to move a visit.
struct SlotPicker: View {
    let doctorId: String?
    let model: SlotsModel
    var disabled = false
    let onPick: (Slot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<14, id: \.self) { n in
                        let d = Calendar.current.date(byAdding: .day, value: n, to: Date()) ?? Date()
                        let on = model.dayOffset == n
                        Button { Haptic.selection(); model.dayOffset = n; Task { await model.load(doctorId: doctorId) } } label: {
                            VStack(spacing: 2) {
                                Text(verbatim: d.formatted(.dateTime.weekday(.abbreviated).locale(L.locale))).font(.ui(13, relativeTo: .footnote))
                                Text(verbatim: d.formatted(.dateTime.day().locale(L.locale))).font(.figure(17))
                            }.frame(width: 56, height: 56)
                            .foregroundStyle(on ? NirColor.onAccent : NirColor.ink)
                            .background(on ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(on ? NirColor.ink : NirColor.rule, lineWidth: 1))
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityLabel(Text(verbatim: d.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale))))
                    }
                }
            }
            if let e = model.error { Text(verbatim: e).font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.ink) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                ForEach(model.slots) { s in
                    Button { onPick(s) } label: { Text(verbatim: Fmt.time(s.startsAt)).font(.figure(16, relativeTo: .body)).frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.kit(.secondary, compact: true)).disabled(disabled)
                }
            }
            if model.loaded && model.slots.isEmpty && model.error == nil { Text("appt.no_slots").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
        }
    }
}

struct AppointmentsView: View {
    @Environment(AppState.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(BadgeStore.self) private var badges
    @State private var vm = ApptVM()
    @State private var confirmCancel: Appointment?
    @State private var moving: Appointment?
    @State private var checkinFor: Appointment?

    private var upcoming: [Appointment] { vm.mine.filter { $0.isUpcoming && !vm.hidden.contains($0.id) }.sorted { $0.startsAt < $1.startsAt } }
    private var past: [Appointment] { vm.mine.filter { !$0.isUpcoming }.sorted { $0.startsAt > $1.startsAt }.prefix(5).map { $0 } }

    var embedded = false

    var body: some View {
        Group {
            if embedded {
                VStack(alignment: .leading, spacing: HomeLayout.sectionGap) { sections }
            } else {
                ScreenScroll(spacing: HomeLayout.sectionGap) {
                    KitPageTitle("appt.title")
                    sections
                }
                .navigationTitle("").navigationBarTitleDisplayMode(.inline)
            }
        }
        .confirmationDialog(Text("appt.cancel.confirm"), isPresented: Binding(get: { confirmCancel != nil }, set: { if !$0 { confirmCancel = nil } }), titleVisibility: .visible) {
            Button("appt.cancel.yes", role: .destructive) {
                if let a = confirmCancel {
                    vm.hidden.insert(a.id)
                    toasts.deferred(L.t("appt.toast_cancelled"), undo: { vm.hidden.remove(a.id) }) { Task { @MainActor in await vm.cancel(a); await badges.refresh() } }
                }
            }
            Button("appt.keep", role: .cancel) {}
        }
        .sheet(item: $moving) { a in RescheduleSheet(appointment: a, vm: vm) }
        .sheet(item: $checkinFor) { a in CheckinSheet(appointment: a, existing: vm.checkin(for: a)) { await vm.load() } }
        .task {
            await vm.load()
            if Launch.has("-book"), let s = vm.slots.slots.first { await vm.book(s) }
        }
        .refreshable { await vm.load(); await badges.refresh() }
        .onRealtime { e in switch e { case .appointment, .notification, .resync: await vm.load(); await badges.refresh(); default: break } }
    }

    @ViewBuilder private var sections: some View {
        if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            SectionHeader("appt.upcoming")
            if upcoming.isEmpty { NirGroup { EmptyState("appt.none").padding(.vertical, 8) } }
            ForEach(upcoming) { a in upcomingCard(a) }
        }
        if !past.isEmpty {
            NirGroup(header: "appt.past") {
                ForEach(past) { a in
                    ListRow(title: Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)), subtitle: Text(verbatim: [a.doctor, a.declineNote.flatMap { plainText($0)?.nilIfBlank }].compactMap { $0 }.joined(separator: " \u{00B7} ")),
                            leading: { IconDisc(symbol: "clock.arrow.circlepath") },
                            trailing: { if a.isCheckedIn { CheckedInTag() } else if a.confirmation == "declined" { StatusTag(key: "appt.declined", .outline) } else if a.status == "cancelled" { StatusTag(key: "appt.cancelled", .quiet) } })
                }
            }
        }
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            SectionHeader("appt.book")
            booking
        }
    }

    private func confirmationTag(_ a: Appointment) -> some View {
        Group {
            switch a.confirmation {
            case "pending": StatusTag(key: "appt.pending", .dashed)
            case "confirmed": StatusTag(key: "appt.confirmed", .solid)
            case "declined": StatusTag(key: "appt.declined", .outline)
            default: StatusTag(key: "state.unknown", .quiet)
            }
        }
    }

    /// One upcoming visit: when, who, why, whether the doctor confirmed, and what can still be done about it.
    private func upcomingCard(_ a: Appointment) -> some View {
        NirGroup {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 16) {
                    NirFigure(value: Fmt.time(a.startsAt), caption: nil, scale: .large).fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                        if let d = a.doctor { Text(verbatim: d).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                        if let r = a.reason, r != "-" { Text(verbatim: plainText(r) ?? "").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                        if let old = a.rescheduledFrom { Text(verbatim: L.t("appt.moved_from", Fmt.weekdayDayMonth(old) + ", " + Fmt.time(old))).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                confirmationTag(a)
            }
            .padding(.vertical, 14)
            .accessibilityElement(children: .combine)
            if a.isCheckedIn {
                HStack { CheckedInTag(); Spacer() }.frame(minHeight: 44)
            } else {
                Button { app.showShare = true } label: { Label("appt.check_in", systemImage: "qrcode").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.accent)
                Button { Haptic.selection(); checkinFor = a } label: {
                    HStack { Label("checkin.title", systemImage: "list.clipboard"); Spacer(minLength: 8); if vm.checkin(for: a) != nil { StatusTag(key: "checkin.sent", .solid) } }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }.buttonStyle(.plain).foregroundStyle(NirColor.accent).accessibilityIdentifier("checkin-open")
                Button { moving = a } label: { Label("appt.reschedule", systemImage: "calendar").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.accent).accessibilityIdentifier("appt-reschedule")
                Button { confirmCancel = a } label: { Text("appt.cancel").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.alert)
            }
        }
    }

    private var booking: some View {
        NirGroup {
            VStack(alignment: .leading, spacing: 14) {
                if vm.doctors.count > 1 {
                    Picker("appt.doctor", selection: Binding(get: { vm.doctor?.id ?? "" }, set: { id in vm.doctor = vm.doctors.first { $0.id == id }; Task { await vm.slots.load(doctorId: vm.doctor?.id) } })) {
                        ForEach(vm.doctors) { Text(verbatim: $0.name ?? "\u{2013}").tag($0.id) }
                    }.pickerStyle(.menu).frame(minHeight: 44)
                } else if let d = vm.doctor { Text(verbatim: d.name ?? "\u{2013}").font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink) }
                Field(label: "appt.reason", text: $vm.reason)
                SlotPicker(doctorId: vm.doctor?.id, model: vm.slots, disabled: vm.busy) { s in Task { await vm.book(s); await badges.refresh() } }
            }
            .padding(.vertical, 14)
        }
    }
}

/// Move a visit to another free time. The doctor confirms again after a move.
struct RescheduleSheet: View {
    let appointment: Appointment
    let vm: ApptVM
    @Environment(BadgeStore.self) private var badges
    @Environment(\.dismiss) private var dismiss
    @State private var model = SlotsModel()
    @State private var error: String?

    var body: some View {
        NirSheet(title: "appt.reschedule") {
            VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                NirGroup {
                    FactRow(label: "appt.current", value: Fmt.weekdayDayMonth(appointment.startsAt) + ", " + Fmt.time(appointment.startsAt))
                    FactRow(label: "appt.doctor", value: appointment.doctor)
                }
                if let error { Notice(verbatim: error, severity: .info) }
                SlotPicker(doctorId: appointment.doctorId, model: model, disabled: vm.busy) { s in
                    Task {
                        do { try await vm.reschedule(appointment, to: s); await badges.refresh(); dismiss() }
                        catch { self.error = error.careText; await model.load(doctorId: appointment.doctorId) }
                    }
                }
            }
        }
        .task { await model.load(doctorId: appointment.doctorId) }
    }
}
