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

    var day: Date { Calendar.current.date(byAdding: .day, value: dayOffset, to: Date())! }

    func load() async {
        do {
            mine = try await APIClient.shared.get("/api/appointments/mine", as: [Appointment].self)
            doctors = try await APIClient.shared.get("/api/doctors", as: [Doctor].self)
            if doctor == nil { doctor = doctors.first }
            await loadSlots()
        } catch { self.error = error.localizedDescription }
    }

    func loadSlots() async {
        guard let d = doctor else { return }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Config.tz
        let c = cal.dateComponents([.year, .month, .day], from: day)
        let ds = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        do { slots = try await APIClient.shared.get("/api/doctors/\(d.id)/slots?date=\(ds)", as: [Slot].self); error = nil } catch { self.error = error.localizedDescription; slots = [] }
    }

    func book(_ s: Slot) async {
        guard let d = doctor else { return }
        busy = true; defer { busy = false }
        do {
            try await APIClient.shared.fire("POST", "/api/appointments", body: ["doctor_id": d.id, "starts_at": JSON.iso(s.startsAt), "reason": reason.isEmpty ? "-" : reason])
            reason = ""; await load()
        } catch { self.error = error.localizedDescription; await loadSlots() }
    }

    func cancel(_ a: Appointment) async {
        do { try await APIClient.shared.fire("DELETE", "/api/appointments/\(a.id)", body: Optional<Empty>.none); await load() } catch { self.error = error.localizedDescription }
    }
}

struct AppointmentsView: View {
    @State private var vm = ApptVM()
    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = Config.tz; f.locale = Locale(identifier: "en_GB"); return f }()
    var body: some View {
        ScreenScroll {
            if let e = vm.error { ErrorBanner(message: e) }
            Card(title: "appt.upcoming") {
                let up = vm.mine.filter { $0.status == "booked" && $0.startsAt > Date() }
                if up.isEmpty { Text("appt.none").foregroundStyle(Color.muted) }
                ForEach(up) { a in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(a.startsAt.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute().locale(L.locale))).font(.body.weight(.semibold))
                            Text(a.doctor ?? "").font(.caption).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        Button("appt.cancel", role: .destructive) { Task { await vm.cancel(a) } }.font(.caption).buttonStyle(.borderless)
                    }
                }
            }
            Card(title: "appt.book") {
                Picker("appt.doctor", selection: Binding(get: { vm.doctor?.id ?? "" }, set: { id in vm.doctor = vm.doctors.first { $0.id == id }; Task { await vm.loadSlots() } })) {
                    ForEach(vm.doctors) { Text($0.name ?? "Doctor").tag($0.id) }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<8, id: \.self) { n in
                            let d = Calendar.current.date(byAdding: .day, value: n, to: Date())!
                            Button { vm.dayOffset = n; Task { await vm.loadSlots() } } label: {
                                VStack(spacing: 2) {
                                    Text(d.formatted(.dateTime.weekday(.abbreviated).locale(L.locale))).font(.caption)
                                    Text(d.formatted(.dateTime.day().locale(L.locale))).font(.headline)
                                }.frame(width: 54, height: 54)
                            }
                            .buttonStyle(.plain)
                            .background(vm.dayOffset == n ? Color.neem : Color.neemSoft, in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(vm.dayOffset == n ? Color.white : Color.ink)
                        }
                    }
                }
                TextField("appt.reason", text: $vm.reason).textFieldStyle(.roundedBorder)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76))], spacing: 8) {
                    ForEach(vm.slots) { s in
                        Button { Task { await vm.book(s) } } label: {
                            Text(Self.clock.string(from: s.startsAt)).font(.subheadline.monospacedDigit()).lineLimit(1).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }.buttonStyle(.bordered).disabled(!s.available || vm.busy).tint(s.available ? .neem : .gray)
                    }
                }
            }
        }
        .navigationTitle("appt.title")
        .task {
            await vm.load()
            #if DEBUG
            if Launch.value("-book") != nil, let s = vm.slots.first(where: { $0.available }) { await vm.book(s) }
            #endif
        }
    }
}
