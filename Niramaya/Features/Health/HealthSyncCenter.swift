import Foundation
import HealthKit
import SwiftUI

struct VitalItem: Encodable {
    let type: String
    let value: Double
    var value2: Double?
    let measuredAt: String
    var source = "healthkit"
    let externalId: String
    enum CodingKeys: String, CodingKey { case type, value, value2, measuredAt = "measured_at", source, externalId = "external_id" }
}

struct SyncReport { var inserted = 0; var updated = 0; var duplicates = 0; var skipped = 0; var found = 0; var failed = 0 }

/// The six things Niramaya reads from Apple Health. It never writes.
enum HType: String, CaseIterable, Identifiable {
    case steps, heartRate = "heart_rate", sleep = "sleep_hours", bloodPressure = "blood_pressure", glucose = "blood_glucose", weight
    var id: String { rawValue }
    var icon: String { switch self { case .steps: "figure.walk"; case .heartRate: "waveform.path.ecg"; case .sleep: "moon"; case .bloodPressure: "heart"; case .glucose: "drop"; case .weight: "scalemass" } }
    var nameKey: String { "vital.\(rawValue)" }
    var sampleType: HKSampleType {
        switch self {
        case .steps: HKQuantityType(.stepCount)
        case .heartRate: HKQuantityType(.heartRate)
        case .sleep: HKCategoryType(.sleepAnalysis)
        case .bloodPressure: HKQuantityType(.bloodPressureSystolic)
        case .glucose: HKQuantityType(.bloodGlucose)
        case .weight: HKQuantityType(.bodyMass)
        }
    }
}

/// Read only Apple Health access, automatic sync through observer queries and background delivery, plus a sync every time the app opens.
@MainActor @Observable
final class HealthSyncCenter {
    static let shared = HealthSyncCenter()
    private let store = HKHealthStore()
    var available: Bool { HKHealthStore.isHealthDataAvailable() }
    var syncing = false
    var lastReport: SyncReport?
    var phoneStepsToday: Double?   // what Apple Health itself says for today (all sources, counted once), to compare with what was sent
    private var rerun = false
    var lastSample: [HType: Date] = [:]
    var statusLoaded = false
    var asked = true        // false means the iOS permission sheet has never been shown
    private var observing = false
    private var lastAttempt = Date.distantPast
    #if DEBUG
    private var fake: Bool { Launch.has("-fakehealth") }
    #else
    private var fake: Bool { false }
    #endif

    private var readTypes: Set<HKObjectType> {
        Set(HType.allCases.map { $0.sampleType as HKObjectType } + [HKQuantityType(.bloodPressureDiastolic), HKQuantityType(.height)])
    }

    // MARK: access

    func refreshAsked() async {
        guard available, !fake else { asked = true; return }
        asked = await withCheckedContinuation { c in
            store.getRequestStatusForAuthorization(toShare: [], read: readTypes) { s, _ in c.resume(returning: s != .shouldRequest) }
        }
    }

    /// Read only. toShare stays empty on purpose.
    func requestAccess() async throws {
        guard available else { throw APIError(code: "HEALTH_UNAVAILABLE", message: "Apple Health is not available on this device.", status: 0) }
        if fake { asked = true; return }
        try await store.requestAuthorization(toShare: [], read: readTypes)
        asked = true
    }

    // MARK: per type status

    func loadStatus() async {
        #if DEBUG
        if fake {
            let now = Date()
            lastSample = [.steps: now.addingTimeInterval(-240), .heartRate: now.addingTimeInterval(-300), .sleep: now.addingTimeInterval(-40000), .bloodPressure: now.addingTimeInterval(-3600), .glucose: now.addingTimeInterval(-7200), .weight: now.addingTimeInterval(-7200)]
            statusLoaded = true; return
        }
        #endif
        guard available else { statusLoaded = true; return }
        var out: [HType: Date] = [:]
        for t in HType.allCases {
            if let s = await newest(t.sampleType) { out[t] = s.endDate }
        }
        lastSample = out; statusLoaded = true
        phoneStepsToday = await stepsToday()
    }

    /// Today so far, from local midnight, counted once across iPhone, Watch and apps. nil when Health returned nothing.
    func stepsToday() async -> Double? {
        #if DEBUG
        if fake { return 2140 }
        #endif
        guard available else { return nil }
        return await withCheckedContinuation { c in
            let pred = HKQuery.predicateForSamples(withStart: Calendar.current.startOfDay(for: Date()), end: Date(), options: .strictStartDate)
            let q = HKStatisticsQuery(quantityType: HKQuantityType(.stepCount), quantitySamplePredicate: pred, options: .cumulativeSum) { _, r, _ in c.resume(returning: r?.sumQuantity()?.doubleValue(for: .count())) }
            store.execute(q)
        }
    }

    /// The newest height and weight in Apple Health, only to offer as a prefill at sign up. Nothing is uploaded from here.
    func latestBody() async -> (heightCm: Double?, weightKg: Double?) {
        #if DEBUG
        if fake { return (168, 64.5) }
        #endif
        let h = (await newest(HKQuantityType(.height))) as? HKQuantitySample
        let w = (await newest(HKQuantityType(.bodyMass))) as? HKQuantitySample
        return (h?.quantity.doubleValue(for: .meterUnit(with: .centi)), w?.quantity.doubleValue(for: .gramUnit(with: .kilo)))
    }

    private func newest(_ type: HKSampleType) async -> HKSample? {
        await withCheckedContinuation { c in
            let q = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, r, _ in c.resume(returning: r?.first) }
            store.execute(q)
        }
    }

    // MARK: automatic sync

    func startObserving(_ app: AppState) {
        guard available, !observing, !fake else { return }
        observing = true
        for t in HType.allCases {
            let q = HKObserverQuery(sampleType: t.sampleType, predicate: nil) { [weak self] _, completion, error in
                Task { @MainActor in
                    if error == nil { _ = try? await self?.sync(app) }
                    completion()
                }
            }
            store.execute(q)
            store.enableBackgroundDelivery(for: t.sampleType, frequency: .immediate) { _, _ in }
        }
    }

    /// Called when the app opens and on pull to refresh. Quiet when Health was never connected.
    func syncOnOpen(_ app: AppState, force: Bool = false) async {
        guard !app.offline, !syncing, force || Date().timeIntervalSince(lastAttempt) > 60 else { return }
        await refreshAsked()
        guard asked else { return }
        _ = try? await sync(app)
        await loadStatus()
    }

    // MARK: reading

    private func samples(_ type: HKSampleType, since: Date, limit: Int = 600) async -> [HKSample] {
        await withCheckedContinuation { cont in
            let pred = HKQuery.predicateForSamples(withStart: since, end: Date(), options: .strictStartDate)
            let q = HKSampleQuery(sampleType: type, predicate: pred, limit: limit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, r, _ in cont.resume(returning: r ?? []) }
            store.execute(q)
        }
    }

    private func hourlySteps(since: Date) async -> [(Date, Double)] {
        await withCheckedContinuation { cont in
            let q = HKStatisticsCollectionQuery(quantityType: HKQuantityType(.stepCount), quantitySamplePredicate: nil, options: .cumulativeSum,
                                                anchorDate: Calendar.current.startOfDay(for: since), intervalComponents: DateComponents(hour: 1))
            q.initialResultsHandler = { _, results, _ in
                var out: [(Date, Double)] = []
                results?.enumerateStatistics(from: since, to: Date()) { s, _ in if let v = s.sumQuantity()?.doubleValue(for: .count()), v > 0 { out.append((s.startDate, v)) } }
                cont.resume(returning: out)
            }
            store.execute(q)
        }
    }

    private func plausible(_ type: String, _ v: Double) -> Bool {
        let r: [String: ClosedRange<Double>] = ["heart_rate": 20...250, "steps": 0...100000, "sleep_hours": 0...24, "blood_pressure": 40...300, "blood_glucose": 20...800, "weight": 1...400]
        return r[type]?.contains(v) ?? false
    }

    func collect(days: Int = 7) async -> [VitalItem] {
        let since = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
        var out: [VitalItem] = []
        func add(_ type: String, _ v: Double, _ at: Date, _ id: String, v2: Double? = nil) {
            guard plausible(type, v), at <= Date() else { return }
            out.append(VitalItem(type: type, value: (v * 10).rounded() / 10, value2: v2, measuredAt: JSON.iso(at), externalId: id))
        }
        // The hour in progress is sent too, stamped now, under the same id as the finished hour will have. The server
        // updates that row, so today's total is current and a late Watch sync corrects an hour already sent.
        for (start, v) in await hourlySteps(since: since) { add("steps", v, min(start.addingTimeInterval(3599), Date()), "steps-\(Int(start.timeIntervalSince1970))") }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let simple: [(HKQuantityTypeIdentifier, String, HKUnit)] = [(.heartRate, "heart_rate", bpm), (.bloodGlucose, "blood_glucose", HKUnit(from: "mg/dL")), (.bodyMass, "weight", .gramUnit(with: .kilo))]
        for (id, name, unit) in simple {
            for s in await samples(HKQuantityType(id), since: since) {
                if let q = s as? HKQuantitySample { add(name, q.quantity.doubleValue(for: unit), q.endDate, s.uuid.uuidString) }
            }
        }
        for s in await samples(HKCorrelationType(.bloodPressure), since: since, limit: 200) {
            guard let c = s as? HKCorrelation else { continue }
            let mmHg = HKUnit.millimeterOfMercury()
            let sys = (c.objects(for: HKQuantityType(.bloodPressureSystolic)).first as? HKQuantitySample)?.quantity.doubleValue(for: mmHg)
            let dia = (c.objects(for: HKQuantityType(.bloodPressureDiastolic)).first as? HKQuantitySample)?.quantity.doubleValue(for: mmHg)
            if let sys, let dia, dia < sys { add("blood_pressure", sys, c.endDate, c.uuid.uuidString, v2: dia) }
        }
        var night: [String: (Double, Date)] = [:]
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue, HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Config.tz
        for s in await samples(HKCategoryType(.sleepAnalysis), since: since, limit: 1000) where asleep.contains((s as? HKCategorySample)?.value ?? -1) {
            let d = cal.dateComponents([.year, .month, .day], from: s.endDate)
            let key = String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
            night[key] = ((night[key]?.0 ?? 0) + s.endDate.timeIntervalSince(s.startDate) / 3600, max(night[key]?.1 ?? .distantPast, s.endDate))
        }
        for (key, (hours, end)) in night { add("sleep_hours", hours, end, "sleep-\(key)") }
        return out
    }

    // MARK: upload

    /// Sends the last week from Apple Health. A request that arrives while one is running is not lost: it runs right after.
    @discardableResult
    func sync(_ app: AppState) async throws -> SyncReport {
        if syncing { rerun = true; return lastReport ?? SyncReport() }
        syncing = true; defer { syncing = false }
        var report = SyncReport()
        repeat {
            rerun = false; lastAttempt = Date()
            report = try await syncOnce(app)
        } while rerun
        return report
    }

    private func syncOnce(_ app: AppState) async throws -> SyncReport {
        #if DEBUG
        let items = fake ? fakeItems() : await collect()
        #else
        let items = await collect()
        #endif
        var report = SyncReport(found: items.count)
        var lastError: Error?
        func add(_ r: BatchResult) { report.inserted += r.inserted; report.updated += r.updated ?? 0; report.duplicates += r.duplicates - (r.updated ?? 0) }
        for start in stride(from: 0, to: items.count, by: 150) {
            let chunk = Array(items[start..<min(start + 150, items.count)])
            do { add(try await post(chunk)) }
            catch let e as APIError where e.status == 422 {
                // one reading was refused, so the whole chunk was. Send them one by one and skip only the bad ones.
                for item in chunk {
                    do { add(try await post([item])) }
                    catch let e as APIError where e.status == 422 { report.skipped += 1 }
                    catch { report.failed += 1; lastError = error }
                }
            } catch { report.failed += chunk.count; lastError = error }
        }
        lastReport = report
        // "Synced" is only claimed when every reading got through. A failure is shown, not hidden.
        if report.failed == 0 { app.noteSynced() } else if let lastError { throw lastError }
        return report
    }

    /// Three tries with a growing pause for a network or server hiccup. A 4xx answer is final and returned at once.
    private func post(_ chunk: [VitalItem]) async throws -> BatchResult {
        var delay: UInt64 = 1_000_000_000
        for attempt in 1...3 {
            do { return try await APIClient.shared.post("/api/patients/me/vitals/batch", ["items": chunk]) }
            catch let e as APIError where (400..<500).contains(e.status) && e.status != 408 && e.status != 429 { throw e }
            catch { if attempt == 3 { throw error }; try? await Task.sleep(nanoseconds: delay); delay *= 3 }
        }
        throw APIError(code: "HEALTH_SYNC_FAILED", message: "Sync failed.", status: 0)
    }

    #if DEBUG
    private func fakeItems() -> [VitalItem] {
        let now = Date()
        var out: [VitalItem] = []
        for i in 0..<12 { out.append(VitalItem(type: "heart_rate", value: Double(66 + i * 2), measuredAt: JSON.iso(now.addingTimeInterval(-Double(i) * 5400)), externalId: "fake-hr-\(i)")) }
        for i in 0..<8 { out.append(VitalItem(type: "steps", value: Double(300 + i * 70), measuredAt: JSON.iso(now.addingTimeInterval(-Double(i) * 3600)), externalId: "fake-steps-\(i)")) }
        out.append(VitalItem(type: "blood_pressure", value: 152, value2: 96, measuredAt: JSON.iso(now.addingTimeInterval(-3600)), externalId: "fake-bp-1"))
        out.append(VitalItem(type: "blood_glucose", value: 132, measuredAt: JSON.iso(now.addingTimeInterval(-7200)), externalId: "fake-glu-1"))
        out.append(VitalItem(type: "weight", value: 68.4, measuredAt: JSON.iso(now.addingTimeInterval(-7200)), externalId: "fake-wt-1"))
        out.append(VitalItem(type: "sleep_hours", value: 6.5, measuredAt: JSON.iso(now.addingTimeInterval(-40000)), externalId: "fake-sleep-1"))
        out.append(VitalItem(type: "heart_rate", value: 900, measuredAt: JSON.iso(now), externalId: "fake-bad-1")) // refused by the server, must be skipped alone
        return out
    }
    #endif

    #if DEBUG
    /// Demo data for the simulator, which has no sensors. Debug builds only: this is the one place that asks to write.
    func writeSamples() async throws {
        let share: Set<HKSampleType> = Set(HType.allCases.map(\.sampleType) + [HKQuantityType(.bloodPressureDiastolic)])
        try await store.requestAuthorization(toShare: share, read: readTypes)
        let now = Date(), cal = Calendar.current
        var objs: [HKObject] = []
        let bpm = HKUnit.count().unitDivided(by: .minute())
        func q(_ id: HKQuantityTypeIdentifier, _ v: Double, _ u: HKUnit, _ at: Date, _ span: TimeInterval = 0) {
            objs.append(HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: u, doubleValue: v), start: at.addingTimeInterval(-span), end: at))
        }
        for day in 0..<3 {
            for h in stride(from: 8, to: 22, by: 2) {
                guard let t = cal.date(bySettingHour: h, minute: 5, second: 0, of: cal.date(byAdding: .day, value: -day, to: now)!), t < now else { continue }
                q(.heartRate, Double(68 + (h * 7 + day * 3) % 24), bpm, t)
                q(.stepCount, Double(250 + (h * 53 + day * 91) % 700), .count(), t, 3000)
            }
            if let t = cal.date(bySettingHour: 7, minute: 30, second: 0, of: cal.date(byAdding: .day, value: -day, to: now)!), t < now {
                q(.bloodGlucose, Double(112 + day * 9), HKUnit(from: "mg/dL"), t)
                let sys = HKQuantitySample(type: HKQuantityType(.bloodPressureSystolic), quantity: HKQuantity(unit: .millimeterOfMercury(), doubleValue: Double(150 - day * 6)), start: t, end: t)
                let dia = HKQuantitySample(type: HKQuantityType(.bloodPressureDiastolic), quantity: HKQuantity(unit: .millimeterOfMercury(), doubleValue: Double(95 - day * 3)), start: t, end: t)
                objs.append(HKCorrelation(type: HKCorrelationType(.bloodPressure), start: t, end: t, objects: [sys, dia]))
                if let bed = cal.date(byAdding: .hour, value: -7, to: t) { objs.append(HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: HKCategoryValueSleepAnalysis.asleepCore.rawValue, start: bed, end: t)) }
            }
        }
        q(.bodyMass, 68.4, .gramUnit(with: .kilo), now.addingTimeInterval(-3600))
        try await store.save(objs)
    }
    #endif
}
