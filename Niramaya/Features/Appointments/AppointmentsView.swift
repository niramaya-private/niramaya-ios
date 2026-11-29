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
    @Environment(\.dynamicTypeSize) private var typeSize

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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize >= .xxLarge ? 128 : 84), spacing: 8)], spacing: 8) {
                ForEach(model.slots) { s in
                    Button { onPick(s) } label: { Text(verbatim: Fmt.time(s.startsAt)).font(.figure(13.5, relativeTo: .body)).lineLimit(1).minimumScaleFactor(0.9).frame(maxWidth: .infinity, minHeight: 44) }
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
                    PageHeader("appt.title", subtitle: "appt.sub", icon: "calendar")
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
        .sheet(isPresented: $booking) { bookingSheet }
        .sheet(item: $moving) { a in RescheduleSheet(appointment: a, vm: vm) }
        .sheet(item: $checkinFor) { a in CheckinSheet(appointment: a, existing: vm.checkin(for: a)) { await vm.load() } }
        .task {
            await vm.load()
            if Launch.has("-book"), let s = vm.slots.slots.first { await vm.book(s) }
        }
        .refreshable { await vm.load(); await badges.refresh() }
        .onRealtime { e in switch e { case .appointment, .notification, .resync: await vm.load(); await badges.refresh(); default: break } }
    }

    @State private var booking = false

    @ViewBuilder private var sections: some View {
        if let e = vm.error { Notice(verbatim: e, severity: .info) { Task { await vm.load() } } }
        if let next = upcoming.first { SummaryHero(headline: countdown(next), caption: [next.doctor, Fmt.weekdayDayMonth(next.startsAt) + ", " + Fmt.time(next.startsAt)].compactMap { $0 }.joined(separator: " \u{00B7} "), detail: L.t(next.tag.key), icon: "calendar") }
        if upcoming.isEmpty {
            FriendlyEmpty(symbol: "calendar", title: "appt.none", reason: "appt.none.reason", actionTitle: "appt.book") { booking = true }
        } else {
            VStack(alignment: .leading, spacing: HomeLayout.inner) {
                SectionHeader("appt.upcoming", caption: "\(upcoming.count)")
                ForEach(Array(upcoming.enumerated()), id: \.element.id) { n, a in upcomingCard(a).nirEntrance(2 + n) }
            }
            Button { Haptic.selection(); booking = true } label: { Label("appt.book", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("appt-book")
        }
        if !past.isEmpty {
            PageSection(title: "appt.past", index: 5) {
                ForEach(past) { a in
                    RichRow(icon: "clock.arrow.circlepath", title: Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)),
                            subtitle: Text(verbatim: [a.doctor, a.declineNote.flatMap { plainText($0)?.nilIfBlank }].compactMap { $0 }.joined(separator: " \u{00B7} ")), chevron: false, trailingBelow: true) {
                        if a.isCheckedIn { CheckedInTag() } else if a.displayStatus != nil || a.confirmation == "declined" { StatusTag(key: a.tag.key, a.tag.style) } else if a.status == "cancelled" { StatusTag(key: "appt.cancelled", .quiet) }
                    }
                }
            }
        }
    }

    private func countdown(_ a: Appointment) -> String {
        let cal = Calendar.current
        let d = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: a.startsAt)).day ?? 0
        if d <= 0 { return L.t("appt.hero.today") }
        if d == 1 { return L.t("appt.hero.tomorrow") }
        return L.t("appt.hero.in_days", d)
    }

    private func steps(_ a: Appointment) -> [StepperStep] {
        let req = L.t("appt.disp.requested"), conf = L.t("appt.disp.confirmed"), comp = L.t("appt.disp.completed")
        let w = a.displayStatus?.lowercased() ?? (a.confirmation == "confirmed" ? "confirmed" : (a.confirmation == "declined" ? "declined" : "requested"))
        switch w {
        case "confirmed": return [.init(label: req, state: .done), .init(label: conf, state: .current), .init(label: comp, state: .todo)]
        case "completed": return [.init(label: req, state: .done), .init(label: conf, state: .done), .init(label: comp, state: .done)]
        case "declined": return [.init(label: req, state: .done), .init(label: L.t("appt.disp.declined"), state: .stopped), .init(label: comp, state: .stopped)]
        case "cancelled": return [.init(label: req, state: .done), .init(label: L.t("appt.disp.cancelled"), state: .stopped), .init(label: comp, state: .stopped)]
        default: return [.init(label: w == "rescheduled" ? L.t("appt.disp.rescheduled") : req, state: .current), .init(label: conf, state: .todo), .init(label: comp, state: .todo)]
        }
    }

    /// One upcoming visit: when, who, why, where it stands, and what can still be done about it.
    private func upcomingCard(_ a: Appointment) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            RichRow(icon: "calendar", title: Text(verbatim: Fmt.weekdayDayMonth(a.startsAt) + ", " + Fmt.time(a.startsAt)),
                    subtitle: Text(verbatim: [a.doctor, a.reason.flatMap { $0 == "-" ? nil : plainText($0) }, a.rescheduledFrom.map { L.t("appt.moved_from", Fmt.weekdayDayMonth($0) + ", " + Fmt.time($0)) }].compactMap { $0 }.joined(separator: " \u{00B7} ")), chevron: false)
            StatusStepper(steps: steps(a)).padding(.horizontal, 4)
            if a.isCheckedIn {
                CheckedInTag().frame(minHeight: 44)
            } else {
                WrapLayout(spacing: 8) {
                    pill("qrcode", "appt.check_in", id: "appt-checkin") { app.showShare = true }
                    pill(vm.checkin(for: a) != nil ? "checkmark.circle" : "list.clipboard", "checkin.title", id: "checkin-open") { checkinFor = a }
                    pill("calendar", "appt.reschedule", id: "appt-reschedule") { moving = a }
                    pill("xmark", "appt.cancel", tint: NirColor.alert, id: "appt-cancel") { confirmCancel = a }
                }
            }
        }
        .padding(KitLayout.panelPadding).frame(maxWidth: .infinity, alignment: .leading).nirLayered()
        .nirSwipe(trailing: a.isCheckedIn ? nil : SwipeAct(icon: "xmark", label: "appt.cancel", tint: NirColor.alert) { confirmCancel = a })
    }

    private func pill(_ icon: String, _ title: LocalizedStringKey, tint: Color = NirColor.accent, id: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptic.selection(); action() } label: {
            Label(title, systemImage: icon).font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(tint).lineLimit(2)
                .padding(.horizontal, 12).frame(minHeight: 44).background(tint == NirColor.alert ? Color.clear : NirColor.mintSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(tint == NirColor.alert ? NirColor.alert.opacity(0.5) : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.kitPress).accessibilityIdentifier(id)
    }

    private var bookingSheet: some View {
        BookingSheet(vm: vm) { await badges.refresh() }
    }
}

/// Book a visit in a bottom sheet: pick the doctor, say why, choose a day on the strip and a time chip. A tick shows when it is booked.
struct BookingSheet: View {
    let vm: ApptVM
    var onBooked: () async -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var done = false

    var body: some View {
        NirSheet(title: "appt.book") {
            if done {
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(NirColor.accent).frame(width: 84, height: 84)
                        CheckStroke().trim(from: 0, to: 1).stroke(NirColor.onAccent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)).frame(width: 36, height: 27)
                    }
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                    Text("appt.booked_title").font(.display(24, relativeTo: .title2)).foregroundStyle(NirColor.ink)
                    Text("appt.booked_sub").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28)
                .task { try? await Task.sleep(for: .milliseconds(1400)); dismiss() }
            } else {
                VStack(alignment: .leading, spacing: KitLayout.stackGap) {
                    if vm.doctors.count > 1 {
                        Picker("appt.doctor", selection: Binding(get: { vm.doctor?.id ?? "" }, set: { id in vm.doctor = vm.doctors.first { $0.id == id }; Task { await vm.slots.load(doctorId: vm.doctor?.id) } })) {
                            ForEach(vm.doctors) { Text(verbatim: $0.name ?? "\u{2013}").tag($0.id) }
                        }.pickerStyle(.menu).frame(minHeight: 44)
                    } else if let d = vm.doctor { Label { Text(verbatim: d.name ?? "\u{2013}").font(.ui(16, .uiMedium)) } icon: { Image(systemName: "stethoscope") }.foregroundStyle(NirColor.ink) }
                    Field(label: "appt.reason", text: Binding(get: { vm.reason }, set: { vm.reason = $0 }))
                    if let e = vm.error { Notice(verbatim: e, severity: .info) }
                    SlotPicker(doctorId: vm.doctor?.id, model: vm.slots, disabled: vm.busy) { s in
                        Task {
                            vm.error = nil
                            await vm.book(s); await onBooked()
                            if vm.error == nil { Haptic.success(); withAnimation(reduce ? nil : .spring(duration: 0.4, bounce: 0.3)) { done = true } }
                        }
                    }
                }
            }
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
