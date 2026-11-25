import Foundation
import HealthKit

struct VitalItem: Encodable {
    let type: String
    let value: Double
    var value2: Double?
    let measuredAt: String
    var source = "healthkit"
    let externalId: String
    enum CodingKeys: String, CodingKey { case type, value, value2, measuredAt = "measured_at", source, externalId = "external_id" }
}

struct SyncReport { var inserted = 0; var duplicates = 0; var skipped = 0; var found = 0 }

/// Reads the last days of Apple Health data and uploads it in batches. Re-sending is safe, the server drops duplicates.
@MainActor
final class HealthKitSync {
    static let shared = HealthKitSync()
    private let store = HKHealthStore()
    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var quantityTypes: [HKQuantityTypeIdentifier] {
        [.stepCount, .heartRate, .restingHeartRate, .bloodGlucose, .bodyMass, .oxygenSaturation, .bodyTemperature, .respiratoryRate, .bloodPressureSystolic, .bloodPressureDiastolic]
    }
    private var shareTypes: Set<HKSampleType> {
        var s = Set(quantityTypes.map { HKQuantityType($0) } as [HKSampleType])
        s.insert(HKCategoryType(.sleepAnalysis))
        return s
    }
    private var readTypes: Set<HKObjectType> {
        var s = Set(quantityTypes.map { HKQuantityType($0) } as [HKObjectType])
        s.insert(HKCategoryType(.sleepAnalysis))
        s.insert(HKCorrelationType(.bloodPressure))
        return s
    }

    func authorize() async throws {
        guard available else { throw APIError(code: "HEALTH_UNAVAILABLE", message: "Apple Health is not available on this device.", status: 0) }
        try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
    }

    // MARK: reading
    private func samples(_ type: HKSampleType, since: Date, limit: Int = 600) async -> [HKSample] {
        await withCheckedContinuation { cont in
            let pred = HKQuery.predicateForSamples(withStart: since, end: Date(), options: .strictStartDate)
            let q = HKSampleQuery(sampleType: type, predicate: pred, limit: limit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, r, _ in
                cont.resume(returning: r ?? [])
            }
            store.execute(q)
        }
    }

    private func hourlySteps(since: Date) async -> [(Date, Double)] {
        await withCheckedContinuation { cont in
            let type = HKQuantityType(.stepCount)
            let q = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: nil, options: .cumulativeSum,
                                                anchorDate: Calendar.current.startOfDay(for: since), intervalComponents: DateComponents(hour: 1))
            q.initialResultsHandler = { _, results, _ in
                var out: [(Date, Double)] = []
                results?.enumerateStatistics(from: since, to: Date()) { s, _ in
                    if let v = s.sumQuantity()?.doubleValue(for: .count()), v > 0 { out.append((s.startDate, v)) }
                }
                cont.resume(returning: out)
            }
            store.execute(q)
        }
    }

    private func plausible(_ type: String, _ v: Double) -> Bool {
        let r: [String: ClosedRange<Double>] = ["heart_rate": 20...250, "resting_heart_rate": 20...200, "steps": 0...100000, "sleep_hours": 0...24, "blood_pressure": 40...300,
                                                "blood_glucose": 20...800, "weight": 1...400, "spo2": 50...100, "temperature": 30...45, "respiratory_rate": 4...80]
        return r[type]?.contains(v) ?? false
    }

    func collect(days: Int = 7) async -> [VitalItem] {
        let since = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
        var out: [VitalItem] = []
        func add(_ type: String, _ v: Double, _ at: Date, _ id: String, v2: Double? = nil) {
            guard plausible(type, v), at <= Date() else { return }
            out.append(VitalItem(type: type, value: (v * 10).rounded() / 10, value2: v2, measuredAt: JSON.iso(at), externalId: id))
        }
        for (start, v) in await hourlySteps(since: since) { add("steps", v, start.addingTimeInterval(3599), "steps-\(Int(start.timeIntervalSince1970))") }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let simple: [(HKQuantityTypeIdentifier, String, HKUnit, Double)] = [
            (.heartRate, "heart_rate", bpm, 1), (.restingHeartRate, "resting_heart_rate", bpm, 1), (.bloodGlucose, "blood_glucose", HKUnit(from: "mg/dL"), 1),
            (.bodyMass, "weight", .gramUnit(with: .kilo), 1), (.oxygenSaturation, "spo2", .percent(), 100), (.bodyTemperature, "temperature", .degreeCelsius(), 1),
            (.respiratoryRate, "respiratory_rate", bpm, 1)]
        for (id, name, unit, scale) in simple {
            for s in await samples(HKQuantityType(id), since: since) {
                if let q = s as? HKQuantitySample { add(name, q.quantity.doubleValue(for: unit) * scale, q.endDate, s.uuid.uuidString) }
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
        let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                                HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
        var cal = Calendar(identifier: .gregorian); cal.timeZone = Config.tz
        for s in await samples(HKCategoryType(.sleepAnalysis), since: since, limit: 1000) where asleep.contains((s as? HKCategorySample)?.value ?? -1) {
            let d = cal.dateComponents([.year, .month, .day], from: s.endDate)
            let key = String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
            let hours = s.endDate.timeIntervalSince(s.startDate) / 3600
            night[key] = ((night[key]?.0 ?? 0) + hours, max(night[key]?.1 ?? .distantPast, s.endDate))
        }
        for (key, (hours, end)) in night { add("sleep_hours", hours, end, "sleep-\(key)") }
        return out
    }

    // MARK: upload
    func sync() async throws -> SyncReport {
        #if DEBUG
        let items = Launch.value("-fakehealth") != nil ? fakeItems() : await collect()
        #else
        let items = await collect()
        #endif
        var report = SyncReport(found: items.count)
        for start in stride(from: 0, to: items.count, by: 150) {
            let chunk = Array(items[start..<min(start + 150, items.count)])
            do {
                let r: BatchResult = try await APIClient.shared.post("/api/patients/me/vitals/batch", ["items": chunk])
                report.inserted += r.inserted; report.duplicates += r.duplicates
            } catch let e as APIError where e.status == 422 {
                // one reading was refused, so the whole chunk was. Send them one by one and skip only the bad ones.
                for item in chunk {
                    do { let r: BatchResult = try await APIClient.shared.post("/api/patients/me/vitals/batch", ["items": [item]]); report.inserted += r.inserted; report.duplicates += r.duplicates }
                    catch let e as APIError where e.status == 422 { report.skipped += 1 }
                }
            }
        }
        UserDefaults.standard.set(Date(), forKey: "lastHealthSync")
        return report
    }

    #if DEBUG
    /// Stands in for HealthKit when its permission sheet cannot be tapped. Exercises the real upload path: batching, dedupe, bad reading handling.
    private func fakeItems() -> [VitalItem] {
        let now = Date()
        var out: [VitalItem] = []
        for i in 0..<12 { out.append(VitalItem(type: "heart_rate", value: Double(66 + i * 2), measuredAt: JSON.iso(now.addingTimeInterval(-Double(i) * 5400)), externalId: "fake-hr-\(i)")) }
        for i in 0..<8 { out.append(VitalItem(type: "steps", value: Double(300 + i * 70), measuredAt: JSON.iso(now.addingTimeInterval(-Double(i) * 3600)), externalId: "fake-steps-\(i)")) }
        out.append(VitalItem(type: "blood_pressure", value: 152, value2: 96, measuredAt: JSON.iso(now.addingTimeInterval(-3600)), externalId: "fake-bp-1"))
        out.append(VitalItem(type: "blood_pressure", value: 138, value2: 88, measuredAt: JSON.iso(now.addingTimeInterval(-90000)), externalId: "fake-bp-2"))
        out.append(VitalItem(type: "blood_glucose", value: 132, measuredAt: JSON.iso(now.addingTimeInterval(-7200)), externalId: "fake-glu-1"))
        out.append(VitalItem(type: "weight", value: 68.4, measuredAt: JSON.iso(now.addingTimeInterval(-7200)), externalId: "fake-wt-1"))
        out.append(VitalItem(type: "sleep_hours", value: 6.5, measuredAt: JSON.iso(now.addingTimeInterval(-40000)), externalId: "fake-sleep-1"))
        out.append(VitalItem(type: "spo2", value: 97, measuredAt: JSON.iso(now.addingTimeInterval(-3000)), externalId: "fake-spo2-1"))
        out.append(VitalItem(type: "heart_rate", value: 900, measuredAt: JSON.iso(now), externalId: "fake-bad-1")) // refused by the server, must be skipped alone
        return out
    }

    /// Demo data for the simulator, which has no sensors. Writes three days of plausible readings into Apple Health.
    func writeSamples() async throws {
        try await authorize()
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
                q(.restingHeartRate, Double(61 + day), bpm, t); q(.oxygenSaturation, 0.97 - Double(day) * 0.005, .percent(), t)
                q(.bloodGlucose, Double(112 + day * 9), HKUnit(from: "mg/dL"), t)
                let sys = HKQuantitySample(type: HKQuantityType(.bloodPressureSystolic), quantity: HKQuantity(unit: .millimeterOfMercury(), doubleValue: Double(150 - day * 6)), start: t, end: t)
                let dia = HKQuantitySample(type: HKQuantityType(.bloodPressureDiastolic), quantity: HKQuantity(unit: .millimeterOfMercury(), doubleValue: Double(95 - day * 3)), start: t, end: t)
                objs.append(HKCorrelation(type: HKCorrelationType(.bloodPressure), start: t, end: t, objects: [sys, dia]))
                if let bed = cal.date(byAdding: .hour, value: -7, to: t) {
                    objs.append(HKCategorySample(type: HKCategoryType(.sleepAnalysis), value: HKCategoryValueSleepAnalysis.asleepCore.rawValue, start: bed, end: t))
                }
            }
        }
        q(.bodyMass, 68.4, .gramUnit(with: .kilo), now.addingTimeInterval(-3600)); q(.bodyTemperature, 36.8, .degreeCelsius(), now.addingTimeInterval(-7200))
        try await store.save(objs)
    }
    #endif
}
