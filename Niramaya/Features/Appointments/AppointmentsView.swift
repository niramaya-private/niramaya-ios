import SwiftUI

@Observable @MainActor
final class ApptVM {
    var mine: [Appointment] = []
    var doctors: [Doctor] = []
    var slots: [Slot] = []
    var doctor: Doctor?
    var dayOffset = 1
    var reason = ""
    var error: String?
    var busy = false
    var hidden: Set<String> = []

    var day: Date { Calendar.current.date(byAdding: .day, value: dayOffset, to: Date())! }
    static func text(_ e: Error) -> String { (e as? APIError).map { L.error($0.code, fallback: $0.message) } ?? e.localizedDescription }

    func load() async {
        do {
            mine = try await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)
            doctors = try await APIClient.shared.get("/api/doctors", as: [Doctor].self)
            if doctor == nil { doctor = doctors.first }
            await loadSlots()
        } catch { self.error = Self.text(error) }
    }

    func loadSlots() async {
        guard let d = doctor else { return }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Config.tz
        let c = cal.dateComponents([.year, .month, .day], from: day)
        let ds = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        do { slots = try await APIClient.shared.get("/api/doctors/\(d.id)/slots?date=\(ds)", as: [Slot].self); error = nil } catch { self.error = Self.text(error); slots = [] }
    }

    func book(_ s: Slot) async {
        guard let d = doctor else { return }
        busy = true; defer { busy = false }
        do {
            try await APIClient.shared.fire("POST", "/api/appointments", body: ["doctor_id": d.id, "starts_at": JSON.iso(s.startsAt), "reason": reason.isEmpty ? "-" : reason])
            Haptic.success(); reason = ""; await load()
        } catch { self.error = Self.text(error); await loadSlots() }
    }

    func cancel(_ a: Appointment) async {
        do { try await APIClient.shared.fire("DELETE", "/api/appointments/\(a.id)", body: Optional<Empty>.none); await load(); hidden.remove(a.id) } catch { hidden.remove(a.id); self.error = Self.text(error) }
    }
}

struct AppointmentsView: View {
    @Environment(AppState.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @State private var vm = ApptVM()
    @State private var confirmCancel: Appointment?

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
            Button("appt.cancel", role: .destructive) {
                if let a = confirmCancel {
                    vm.hidden.insert(a.id)
                    toasts.deferred(L.t("appt.toast_cancelled"), undo: { vm.hidden.remove(a.id) }) { Task { @MainActor in await vm.cancel(a) } }
                }
            }
            Button("common.cancel", role: .cancel) {}
        }
        .task {
            await vm.load()
            if Launch.has("-book"), let s = vm.slots.first(where: { $0.available }) { await vm.book(s) }
        }
        .refreshable { await vm.load() }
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
                    ListRow(icon: "clock.arrow.circlepath", title: Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)), subtitle: Text(verbatim: a.doctor ?? "")) { if a.isCheckedIn { CheckedInTag() } }
                }
            }
        }
        VStack(alignment: .leading, spacing: HomeLayout.inner) {
            SectionHeader("appt.book")
            booking
        }
    }

    /// One upcoming visit: when, who, why, and either the Checked in state (from the desk device) or the check in action.
    private func upcomingCard(_ a: Appointment) -> some View {
        NirGroup {
            AdaptiveStack(spacing: 16, alignment: .top) {
                NirFigure(value: Fmt.time(a.startsAt), caption: nil, scale: .large)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                    if let d = a.doctor { Text(verbatim: d).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                    if let r = a.reason, r != "-" { Text(verbatim: r).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .accessibilityElement(children: .combine)
            if a.isCheckedIn {
                HStack { CheckedInTag(); Spacer() }.frame(minHeight: 44)
            } else {
                Button { app.showShare = true } label: { Label("appt.check_in", systemImage: "qrcode").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.accent)
            }
            if !a.isCheckedIn {
                Button { confirmCancel = a } label: { Text("appt.cancel").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }
                    .buttonStyle(.plain).foregroundStyle(NirColor.alert)
            }
        }
    }

    private var booking: some View {
        NirGroup {
            VStack(alignment: .leading, spacing: 14) {
                if vm.doctors.count > 1 {
                    Picker("appt.doctor", selection: Binding(get: { vm.doctor?.id ?? "" }, set: { id in vm.doctor = vm.doctors.first { $0.id == id }; Task { await vm.loadSlots() } })) {
                        ForEach(vm.doctors) { Text(verbatim: $0.name ?? "-").tag($0.id) }
                    }.pickerStyle(.menu).frame(minHeight: 44)
                } else if let d = vm.doctor { Text(verbatim: d.name ?? "-").font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<8, id: \.self) { n in
                            let d = Calendar.current.date(byAdding: .day, value: n, to: Date())!
                            let on = vm.dayOffset == n
                            Button { Haptic.selection(); vm.dayOffset = n; Task { await vm.loadSlots() } } label: {
                                VStack(spacing: 2) {
                                    Text(verbatim: d.formatted(.dateTime.weekday(.abbreviated).locale(L.locale))).font(.ui(13, relativeTo: .footnote))
                                    Text(verbatim: d.formatted(.dateTime.day().locale(L.locale))).font(.figure(17))
                                }.frame(width: 56, height: 56)
                                .foregroundStyle(on ? NirColor.onAccent : NirColor.ink)
                                .background(on ? NirColor.ink : Color.clear, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(on ? NirColor.ink : NirColor.rule, lineWidth: 1))
                            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                Field(label: "appt.reason", text: $vm.reason)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                    ForEach(vm.slots) { s in
                        Button { Task { await vm.book(s) } } label: {
                            Text(verbatim: Fmt.time(s.startsAt)).font(.figure(16, relativeTo: .body)).frame(maxWidth: .infinity, minHeight: 44)
                        }.buttonStyle(.kit(.secondary, compact: true)).disabled(!s.available || vm.busy)
                    }
                }
                if vm.slots.isEmpty { Text("appt.no_slots").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
            }
            .padding(.vertical, 14)
        }
    }
}
