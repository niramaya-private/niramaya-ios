import SwiftUI

// Design v3 shared layer (spec 0039). Flat, neutral, data first. Nothing here holds a sample value:
// every component shows what it is given, and a missing value is a dash with the word Unknown.

// MARK: - Brand mark

/// The only brand moment: a flat ring-and-dot mark and the Fraunces wordmark. Used on launch, welcome and
/// sign in. Never inside a working screen, never animated, never a character.
struct NirBrandMark: View {
    var size: CGFloat = 28
    var wordmark = true
    /// True on the pine launch ground.
    var onDark = false

    var body: some View {
        HStack(spacing: size * 0.36) {
            ZStack {
                Circle().strokeBorder(onDark ? NirColor.onAccent : NirColor.ink, lineWidth: size * 0.09)
                Circle().fill(onDark ? NirColor.onAccent : NirColor.accent).frame(width: size * 0.3, height: size * 0.3)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            if wordmark {
                Text(verbatim: "Niramaya")
                    .font(.nirFixed(.brand, size: size * 0.86))
                    .tracking(-size * 0.01)
                    .foregroundStyle(onDark ? NirColor.onAccent : NirColor.ink)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Niramaya"))
    }
}

// MARK: - Grouped list

/// A grouped list in the iOS Settings sense: an optional header above, one white surface (radius 12, hairline)
/// holding rows that are separated by inset hairlines. Use this instead of one card per row.
struct NirGroup<Content: View>: View {
    var header: LocalizedStringKey?
    var footer: LocalizedStringKey?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header {
                Text(header).font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                    .padding(.horizontal, 4).accessibilityAddTraits(.isHeader)
            }
            RowGroup { content }
            if let footer {
                Text(footer).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2).padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Figures

/// A figure as the hero: big tabular number, unit beside it, a caption under it. No value is a dash and the
/// word Unknown, never a zero and never green.
struct NirFigure: View {
    enum Scale {
        case hero, large, row
        var size: CGFloat { switch self { case .hero: 48; case .large: 32; case .row: 20 } }
        var style: Font.TextStyle { switch self { case .hero: .largeTitle; case .large: .title; case .row: .title3 } }
    }
    var value: String?
    var unit: LocalizedStringKey?
    var caption: LocalizedStringKey?
    var scale: Scale = .large

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: value ?? "\u{2013}")
                    .font(.nir(.mono, size: scale.size, relativeTo: scale.style))
                    .foregroundStyle(value == nil ? NirColor.dim : NirColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.5)
                if value != nil, let unit {
                    Text(unit).font(.ui(scale == .row ? 13 : 15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
                }
            }
            if let caption {
                Text(caption).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
            }
            if value == nil {
                Text("state.unknown").font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A trend line for real readings. `points` are in time order; a nil is a gap (the line breaks, nothing is
/// drawn or interpolated). Fewer than two known points shows a dashed Unknown line, never a flat line.
struct NirTrend: View {
    var points: [Double?]
    var height: CGFloat = 56

    var body: some View {
        let known = points.compactMap { $0 }
        if known.count < 2 {
            HStack(spacing: 8) {
                Capsule().strokeBorder(NirColor.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4])).frame(height: 1)
                Text("state.unknown").font(.ui(12, relativeTo: .caption)).foregroundStyle(NirColor.dim2)
            }.frame(height: height)
        } else {
            let lo = known.min() ?? 0, hi = known.max() ?? 1
            let span = max(hi - lo, 0.0001)
            Canvas { ctx, size in
                let n = max(points.count - 1, 1)
                var path = Path(); var pen = false
                var lastPoint: CGPoint?
                for (i, p) in points.enumerated() {
                    guard let p else { pen = false; continue }
                    let pt = CGPoint(x: size.width * CGFloat(i) / CGFloat(n), y: size.height - 4 - (size.height - 8) * CGFloat((p - lo) / span))
                    if pen { path.addLine(to: pt) } else { path.move(to: pt) }
                    pen = true; lastPoint = pt
                }
                ctx.stroke(path, with: .color(NirColor.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let l = lastPoint { ctx.fill(Path(ellipseIn: CGRect(x: l.x - 3.5, y: l.y - 3.5, width: 7, height: 7)), with: .color(NirColor.accent)) }
            }
            .frame(height: height)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Connections

/// What a connection is doing right now. Decided by the caller from real data (a HealthKit authorisation and
/// a real last sync, or a real device grant). `unknown` is for when the app cannot tell, and is never green.
enum ConnectionStatus {
    case connected, idle, notConnected, unknown
    var key: LocalizedStringKey {
        switch self {
        case .connected: "connection.connected"
        case .idle: "connection.idle"
        case .notConnected: "connection.not_connected"
        case .unknown: "state.unknown"
        }
    }
}

/// The status pill of a connection: a solid accent dot and word when connected, a hollow dot when idle, a
/// dashed pill and a dash when not connected or unknown. Always a shape plus a word.
struct ConnectionPill: View {
    let status: ConnectionStatus
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 6) {
            switch status {
            case .connected: Circle().fill(NirColor.accent).frame(width: 8, height: 8)
            case .idle: Circle().strokeBorder(NirColor.accent, lineWidth: 1.5).frame(width: 8, height: 8)
            case .notConnected, .unknown: Image(systemName: "minus").font(.system(size: 9, weight: .heavy))
            }
            Text(status.key).font(.ui(13, .uiStrong, relativeTo: .footnote)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
        }
        .foregroundStyle(status == .connected || status == .idle ? NirColor.ink : NirColor.dim2)
        .padding(.horizontal, 10).frame(minHeight: 26)
        .overlay {
            if status == .notConnected || status == .unknown {
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(NirColor.rule, lineWidth: 1)
            }
        }
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: typeSize.isAccessibilitySize)
    }
}

/// One labelled fact in a connection: a label and a value. A nil value or nil date is a dash.
struct ConnectionFact: Identifiable {
    let id = UUID()
    let label: LocalizedStringKey
    let value: String?
    let date: Date?
    /// A text value (a doctor, a device name, a list of scopes) exactly as the API or HealthKit gave it.
    init(_ label: LocalizedStringKey, _ value: String?) { self.label = label; self.value = value; self.date = nil }
    /// A real timestamp, shown as an absolute date and time plus how long ago.
    init(_ label: LocalizedStringKey, date: Date?) { self.label = label; self.value = nil; self.date = date }
}

/// One connected source: Apple Health (the real last sync and what was synced), or the clinic desk device that
/// scanned the QR or checked the patient in (device name, when, which doctor, which scopes, grant expiry).
/// The caller maps real data into `facts`; the row never invents any.
struct ConnectionRow: View {
    let icon: String
    /// A name from the API or the system (a device, "Apple Health"). Verbatim.
    let name: String
    let status: ConnectionStatus
    var facts: [ConnectionFact] = []
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button { Haptic.selection(); action() } label: { content }.buttonStyle(.plain)
        } else { content }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveStack(spacing: 12, alignment: .center) {
                Image(systemName: icon).font(.system(size: 18, weight: .regular)).foregroundStyle(NirColor.dim2)
                    .frame(width: 28).accessibilityHidden(true)
                Text(verbatim: name).font(.ui(16, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                ConnectionPill(status: status)
                if action != nil { Chevron() }
            }
            if !facts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(facts) { f in
                        AdaptiveStack(spacing: 8, alignment: .firstTextBaseline) {
                            Text(f.label).font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
                            Spacer(minLength: 8)
                            factValue(f)
                        }
                    }
                }
                .padding(.leading, 40)
            }
        }
        .padding(.vertical, 12).frame(minHeight: 56, alignment: .leading).contentShape(Rectangle())
    }

    @ViewBuilder private func factValue(_ f: ConnectionFact) -> some View {
        if let d = f.date {
            Text(verbatim: "\(d.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(L.locale))), \(d.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated).locale(L.locale)))")
                .font(.figure(13, relativeTo: .footnote)).foregroundStyle(NirColor.ink).multilineTextAlignment(.trailing)
        } else if let v = f.value, !v.isEmpty {
            Text(verbatim: v).font(.ui(13.5, .uiMedium, relativeTo: .footnote)).foregroundStyle(NirColor.ink).multilineTextAlignment(.trailing)
        } else {
            Text(verbatim: "\u{2013}").font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.dim)
                .accessibilityLabel(Text("state.unknown"))
        }
    }
}

// MARK: - Page header

/// The plain top of a tab page: a large title and one factual line. No tagline, no illustration.
struct NirPageHeader: View {
    let title: LocalizedStringKey
    var detail: String?
    var body: some View { KitPageTitle(title, meta: detail) }
}
