import SwiftUI
import Charts

/// What the Trends card can show. The raw type names are the API's.
enum TrendMetric: String, CaseIterable, Identifiable {
    case steps, heartRate = "heart_rate", bloodPressure = "blood_pressure", sleep = "sleep_hours"
    var id: String { rawValue }
    var titleKey: String { switch self { case .steps: "home.steps"; case .heartRate: "home.hr"; case .bloodPressure: "home.bp"; case .sleep: "home.sleep" } }
    var unitKey: String { switch self { case .steps: "trend.unit.steps"; case .heartRate: "home.hr.bpm"; case .bloodPressure: "home.bp.unit"; case .sleep: "home.sleep.h" } }
}

enum TrendRange: Int, CaseIterable, Identifiable {
    case week = 7, month = 30, quarter = 90
    var id: Int { rawValue }
    var label: String { switch self { case .week: "7D"; case .month: "30D"; case .quarter: "90D" } }
}

/// One day on the chart. `v2` is the diastolic value of a blood pressure day. A day with nothing on file has no point at all.
struct TrendPoint: Identifiable, Equatable {
    let date: Date
    let v: Double
    var v2: Double?
    var seg: Int
    var id: Date { date }
}

private struct StepDay: Decodable { let date: String; let steps: Double }

/// Loads one metric over one range as one value per day. Steps use the API's daily totals; the others are the day's average of the readings the API holds.
@Observable @MainActor
final class TrendsVM {
    var points: [TrendPoint] = []
    var loading = false
    var failed = false
    private var cache: [String: [TrendPoint]] = [:]
    private static var dailyRouteMissing = false
    private static let dayFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = Config.tz; f.locale = Locale(identifier: "en_US_POSIX"); return f }()

    func invalidate() { cache = [:] }

    func load(_ m: TrendMetric, _ r: TrendRange) async {
        let key = "\(m.rawValue)-\(r.rawValue)"
        if let c = cache[key] { points = c; failed = false; return }
        loading = true; defer { if !Task.isCancelled { loading = false } }
        let cal = Calendar.current
        var perDay: [Date: (Double, Double?)] = [:]
        do {
            var daily: [StepDay]?
            if m == .steps, !Self.dailyRouteMissing {
                do { daily = try await APIClient.shared.get("/api/patients/me/vitals/steps/daily?days=\(r.rawValue)", as: [StepDay].self) }
                catch let e as APIError where e.status == 404 { Self.dailyRouteMissing = true }   // an older server: do not ask again this launch
                catch {}
            }
            if let days = daily {
                let f = Self.dayFormat
                for d in days { if let dt = f.date(from: d.date) { perDay[cal.startOfDay(for: dt)] = (d.steps, nil) } }
            } else {
                // The daily totals route may not exist on an older server: fall back to the readings (the newest 1000 of the range).
                let rows = try await APIClient.shared.get("/api/patients/me/vitals?type=\(m.rawValue)&days=\(r.rawValue)&limit=1000", as: [VitalRow].self)
                let by = Dictionary(grouping: rows) { cal.startOfDay(for: $0.measuredAt) }
                for (day, rs) in by {
                    switch m {
                    case .steps, .sleep: perDay[day] = (rs.reduce(0) { $0 + $1.value }, nil)
                    case .heartRate: perDay[day] = (rs.reduce(0) { $0 + $1.value } / Double(rs.count), nil)
                    case .bloodPressure:
                        let d2 = rs.compactMap(\.value2)
                        perDay[day] = (rs.reduce(0) { $0 + $1.value } / Double(rs.count), d2.isEmpty ? nil : d2.reduce(0, +) / Double(d2.count))
                    }
                }
            }
            failed = false
        } catch { if Task.isCancelled { return }; failed = true }
        // A load that was replaced by a newer one (the range or reload changed) must not write its result over the newer one.
        if Task.isCancelled { return }
        var seg = 0, prev: Date?
        let out: [TrendPoint] = perDay.keys.sorted().map { day in
            if let p = prev, cal.dateComponents([.day], from: p, to: day).day ?? 0 > 1 { seg += 1 }
            prev = day
            return TrendPoint(date: day, v: perDay[day]!.0, v2: perDay[day]!.1, seg: seg)
        }
        if !failed { cache[key] = out }
        points = out
    }
}

/// The Trends card: one metric over 7, 30 or 90 days as an area and line with a gradient, a draggable scrubber that shows the value and
/// the day, gaps for days with nothing, and a plain empty state. Values are what the API holds; nothing is judged here, except the
/// blood pressure reference band, which is a drawn guide (see `TrendReference`) and not a verdict on a reading.
struct TrendsCard: View {
    @State private var vm = TrendsVM()
    @State private var metric: TrendMetric = Launch.value("-trend").flatMap(TrendMetric.init(rawValue:)) ?? .steps
    @State private var range: TrendRange = Launch.value("-range").flatMap(Int.init).flatMap(TrendRange.init(rawValue:)) ?? .week
    @State private var selected: Date?
    @State private var reveal: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dynamicTypeSize) private var size
    var reload = 0

    private var picked: TrendPoint? {
        guard let s = selected else { return nil }
        return vm.points.min { abs($0.date.timeIntervalSince(s)) < abs($1.date.timeIntervalSince(s)) }
    }
    private var shown: TrendPoint? { picked ?? vm.points.last }

    private func valueText(_ p: TrendPoint) -> String {
        switch metric {
        case .steps: return Int(p.v.rounded()).formatted(.number.locale(L.locale))
        case .heartRate: return Int(p.v.rounded()).formatted(.number.locale(L.locale))
        case .bloodPressure: return p.v2.map { "\(Int(p.v.rounded()))/\(Int($0.rounded()))" } ?? "\(Int(p.v.rounded()))"
        case .sleep: return p.v.formatted(.number.precision(.fractionLength(1)).locale(L.locale))
        }
    }

    var body: some View {
        #if DEBUG
        let _ = Launch.has("-printchanges") ? Self._printChanges() : ()
        #endif
        return VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center) { titleText; Spacer(minLength: 8); rangeChips }
                VStack(alignment: .leading, spacing: 4) { titleText; rangeChips }
            }
            metricPills
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: shown.map(valueText) ?? "\u{2013}").font(.nir(.mono, size: 34, relativeTo: .largeTitle)).foregroundStyle(shown == nil ? NirColor.dim : NirColor.ink)
                        .lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                    if shown != nil { Text(LocalizedStringKey(metric.unitKey)).font(.ui(14, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2) }
                }
                Text(verbatim: caption).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            chart
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).nirLayered()
        .task(id: "\(metric.rawValue)-\(range.rawValue)-\(reload)") {
            selected = nil
            await vm.load(metric, range)
            if !reduce {
                reveal = 0
                withAnimation(.easeOut(duration: 0.7)) { reveal = 1 }
            }
        }
        .sensoryFeedback(.selection, trigger: picked?.date)
        .onChange(of: reload) { _, _ in vm.invalidate() }
    }

    private var titleText: some View {
        Text("trend.title").font(.display(22, relativeTo: .title3)).foregroundStyle(NirColor.ink).accessibilityAddTraits(.isHeader)
    }

    private var caption: String {
        if vm.loading && vm.points.isEmpty { return L.t("trend.loading") }
        if vm.failed { return L.t("trend.failed") }
        guard let s = shown else { return L.t("trend.none") }
        return picked != nil ? s.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.locale)) : L.t("trend.latest", s.date.formatted(.dateTime.day().month(.abbreviated).locale(L.locale)))
    }

    private var rangeChips: some View {
        HStack(spacing: 4) {
            ForEach(TrendRange.allCases) { r in
                Button { Haptic.selection(); withAnimation(reduce ? nil : .smooth(duration: 0.3)) { range = r } } label: {
                    Text(verbatim: r.label).font(.ui(12.5, .uiStrong, relativeTo: .caption)).foregroundStyle(range == r ? NirColor.onAccent : NirColor.dim2)
                        .lineLimit(1).fixedSize().padding(.horizontal, 10).frame(minHeight: 30).background(range == r ? NirColor.ink : Color.clear, in: Capsule())
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(range == r ? .isSelected : [])
            }
        }
    }

    /// Two columns of equal pills: nothing is ever cut off or hidden behind a scroll, and a long label (or a large text size) wraps to two lines.
    private var metricPills: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(TrendMetric.allCases) { m in
                Button { Haptic.selection(); withAnimation(reduce ? nil : .smooth(duration: 0.3)) { metric = m } } label: {
                    Text(LocalizedStringKey(m.titleKey)).font(.ui(14, .uiStrong, relativeTo: .subheadline)).foregroundStyle(metric == m ? NirColor.onAccent : NirColor.ink)
                        .lineLimit(2).multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 40)
                        .background(metric == m ? NirColor.ink : NirColor.wash, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.kitPress).accessibilityAddTraits(metric == m ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var chart: some View {
        let h: CGFloat = size.isAccessibilitySize ? 180 : 170
        if vm.points.count < 2 {
            VStack(spacing: 8) {
                Capsule().strokeBorder(NirColor.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])).frame(height: 1)
                if vm.points.count == 1 || (!vm.loading && !vm.failed) {
                    Text(vm.points.isEmpty ? "state.unknown" : "trend.one_day").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                }
            }
            .frame(height: h)
        } else {
            let lo = vm.points.map { min($0.v, $0.v2 ?? $0.v) }.min() ?? 0, hi = vm.points.map(\.v).max() ?? 1
            let band = metric == .bloodPressure ? TrendReference.bloodPressure : nil
            let yLo = min(lo, band?.lowerBound ?? lo), yHi = max(hi, band?.upperBound ?? hi)
            let pad = max((yHi - yLo) * 0.15, 1)
            let floorY = metric == .steps || metric == .sleep ? 0 : yLo - pad
            Chart {
                if let band {
                    RectangleMark(yStart: .value("lo", band.lowerBound), yEnd: .value("hi", band.upperBound)).foregroundStyle(NirColor.accent.opacity(0.08))
                }
                ForEach(vm.points) { p in
                    AreaMark(x: .value("day", p.date, unit: .day), yStart: .value("base", floorY), yEnd: .value("v", p.v), series: .value("s", "a\(p.seg)"))
                        .interpolationMethod(.monotone)
                        .foregroundStyle(LinearGradient(colors: [NirColor.accent.opacity(0.34), NirColor.accent.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("day", p.date, unit: .day), y: .value("v", p.v), series: .value("s", "l\(p.seg)"))
                        .interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)).foregroundStyle(NirColor.accent)
                    if let v2 = p.v2 {
                        LineMark(x: .value("day", p.date, unit: .day), y: .value("v2", v2), series: .value("s", "d\(p.seg)"))
                            .interpolationMethod(.monotone).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).foregroundStyle(NirColor.dim2)
                    }
                    if vm.points.count <= 31 { PointMark(x: .value("day", p.date, unit: .day), y: .value("v", p.v)).symbolSize(range == .week ? 40 : 14).foregroundStyle(NirColor.accent) }
                }
                if let s = picked {
                    RuleMark(x: .value("day", s.date, unit: .day)).lineStyle(StrokeStyle(lineWidth: 1.2)).foregroundStyle(NirColor.ink.opacity(0.5))
                    PointMark(x: .value("day", s.date, unit: .day), y: .value("v", s.v)).symbolSize(90).foregroundStyle(NirColor.accent)
                }
            }
            .chartXSelection(value: $selected)
            .chartYScale(domain: floorY...(yHi + pad))
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in AxisGridLine().foregroundStyle(NirColor.rule); AxisValueLabel().font(.ui(11)).foregroundStyle(NirColor.dim2) } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: range == .week ? 7 : 4)) { _ in AxisValueLabel(format: range == .week ? .dateTime.weekday(.narrow) : .dateTime.day().month(.abbreviated), centered: false).font(.ui(11)).foregroundStyle(NirColor.dim2) } }
            .frame(height: h)
            .mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) } }
            .accessibilityLabel(Text(verbatim: L.t("trend.a11y", L.t(metric.titleKey), range.label)))
            .accessibilityValue(Text(verbatim: shown.map(valueText) ?? L.t("state.unknown")))
        }
    }
}

/// A guide drawn behind the blood pressure line: the range usually quoted for the top number. It is a reference to read against and never
/// a verdict. The API owns what counts as out of range (the `flag` on a reading); move this to the server when it serves reference ranges.
enum TrendReference {
    static let bloodPressure: ClosedRange<Double> = 90...120
}
