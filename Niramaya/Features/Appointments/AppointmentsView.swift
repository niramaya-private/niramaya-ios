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
    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = Config.tz; f.locale = Locale(identifier: "en_GB"); return f }()

    private var upcoming: [Appointment] { vm.mine.filter { $0.status == "booked" && $0.startsAt > Date() && !vm.hidden.contains($0.id) } }
    private var past: [Appointment] { vm.mine.filter { $0.status != "booked" || $0.startsAt <= Date() }.sorted { $0.startsAt > $1.startsAt }.prefix(5).map { $0 } }

    var embedded = false

    var body: some View {
        Group {
            if embedded {
                VStack(alignment: .leading, spacing: HomeLayout.sectionGap) { sections }
            } else {
                ScreenScroll(spacing: 16) {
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
            SectionHeader("appt.upcoming")
            if upcoming.isEmpty { EmptyCard("appt.none") }
            ForEach(upcoming) { a in
                Card {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Text(verbatim: a.startsAt.formatted(.dateTime.month(.abbreviated).locale(L.locale))).font(.ui(13, .uiMedium)).textCase(.uppercase).foregroundStyle(NirColor.ink)
                            Text(verbatim: a.startsAt.formatted(.dateTime.day().locale(L.locale))).font(.display(30, relativeTo: .title)).foregroundStyle(NirColor.ink)
                            Text(verbatim: a.startsAt.formatted(.dateTime.weekday(.abbreviated).locale(L.locale))).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                        }.frame(width: 64).padding(.vertical, 8).background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.sm))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: a.doctor ?? "").font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink)
                            Text(verbatim: Fmt.time(a.startsAt)).font(.figure(16, relativeTo: .body)).foregroundStyle(NirColor.ink)
                            if let r = a.reason, r != "-" { Text(verbatim: r).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                        }
                    }
                    AdaptiveStack(spacing: 12) {
                        Button { app.showShare = true } label: { Text("appt.check_in") }.buttonStyle(.kit(.primary, fullWidth: true))
                        Button { confirmCancel = a } label: { Text("appt.cancel") }.buttonStyle(.kit(.destructive, fullWidth: true))
                    }
                }
            }
            if !past.isEmpty {
                SectionHeader("appt.past")
                RowGroup {
                    ForEach(past) { a in
                        ListRow(icon: "clock.arrow.circlepath", title: Text(verbatim: Fmt.weekdayDayMonth(a.startsAt)), subtitle: Text(verbatim: a.doctor ?? "")) { EmptyView() }
                    }
                }
            }
            SectionHeader("appt.book")
            booking
    }

    private var booking: some View {
        Card {
            if vm.doctors.count > 1 {
                Picker("appt.doctor", selection: Binding(get: { vm.doctor?.id ?? "" }, set: { id in vm.doctor = vm.doctors.first { $0.id == id }; Task { await vm.loadSlots() } })) {
                    ForEach(vm.doctors) { Text($0.name ?? "Doctor").tag($0.id) }
                }.pickerStyle(.menu).frame(minHeight: 44)
            } else if let d = vm.doctor { Text(verbatim: d.name ?? "").font(.ui(16, .uiMedium)).foregroundStyle(NirColor.ink) }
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
                            .foregroundStyle(on ? NirColor.background : NirColor.ink).background(on ? NirColor.ink : NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.sm))
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            Field(label: "appt.reason", text: $vm.reason)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                ForEach(vm.slots) { s in
                    Button { Task { await vm.book(s) } } label: {
                        Text(verbatim: Self.clock.string(from: s.startsAt)).font(.figure(16, relativeTo: .body)).frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.kit(.secondary, compact: true)).disabled(!s.available || vm.busy)
                }
            }
            if vm.slots.isEmpty { Text("appt.no_slots").font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
        }
    }
}
