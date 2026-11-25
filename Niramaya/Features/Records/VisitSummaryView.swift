import SwiftUI

struct VisitSummaryView: View {
    let visit: VisitSummary
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var english = false

    private var lines: [String] { english ? (visit.linesEnglish ?? visit.lines) : visit.lines }

    var body: some View {
        ScreenScroll(spacing: Space.l) {
            PageHeader(verbatimTitle: L.t("visit.on", Fmt.dayMonth(visit.createdAt)), subtitle: visit.number.map { L.t("visit.rx_number", $0) })
            HStack(spacing: Space.s) {
                StateChip(.confirmed, "visit.signed_by_doctor")
                if visit.machineTranslated && !english { StateChip(.draft, "visit.machine_chip") }
            }
            if visit.machineTranslated, let en = visit.linesEnglish, !en.isEmpty {
                Segments(options: [(false, LocalizedStringKey(Config.languages.first { $0.code == visit.language }?.name ?? visit.language)), (true, "English")], selection: $english)
            }
            Card {
                Text("visit.found").font(.sectionTitle).foregroundStyle(Color.muted)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(verbatim: l).font(.bodyUI).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
                }
                if let meds = visit.medicines, !meds.isEmpty {
                    Divider().overlay(Color.line)
                    Text("visit.medicines").font(.sectionTitle).foregroundStyle(Color.muted)
                    ForEach(Array(meds.enumerated()), id: \.offset) { _, m in Text(verbatim: "\(m.name ?? "") \(m.doseText ?? "")").font(.data(16, .medium, relativeTo: .body)).foregroundStyle(Color.ink) }
                }
                HStack { SourceChip(text: L.t("source.visit_note")); if let n = visit.number { SourceChip(text: L.t("source.rx", n)) } }
            }
            if visit.machineTranslated && !english { Notice("visit.machine_warning", severity: .check) }
            Button { app.askPrefill = L.t("visit.ask_q", Fmt.dayMonth(visit.createdAt)); app.tab = 2 } label: {
                HStack(spacing: Space.s) { NirmayaView(state: .idle, size: 32); Text("visit.ask") }
            }.buttonStyle(.primary)
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
