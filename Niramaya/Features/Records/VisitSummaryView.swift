import SwiftUI

struct VisitSummaryView: View {
    let visit: VisitSummary
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var english = false

    private var lines: [String] { english ? (visit.linesEnglish ?? visit.lines) : visit.lines }

    var body: some View {
        ScreenScroll(spacing: HomeLayout.sectionGap) {
            KitPageTitle(verbatim: L.t("visit.on", Fmt.dayMonth(visit.createdAt)), meta: visit.number.map { L.t("visit.rx_number", $0) })
            HStack(spacing: 8) {
                StateChip(.confirmed, "visit.signed_by_doctor")
                if visit.machineTranslated && !english { StateChip(.draft, "visit.machine_chip") }
            }
            if visit.machineTranslated, let en = visit.linesEnglish, !en.isEmpty {
                Segments(options: [(false, LocalizedStringKey(Config.languages.first { $0.code == visit.language }?.name ?? visit.language)), (true, "English")], selection: $english)
            }
            NirGroup(header: "visit.found") {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(verbatim: l).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                }
            }
            if let meds = visit.medicines, !meds.isEmpty {
                NirGroup(header: "visit.medicines") {
                    ForEach(Array(meds.enumerated()), id: \.offset) { _, m in
                        Text(verbatim: "\(m.name ?? "") \(m.doseText ?? "")").font(.ui(16, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.ink)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) { SourceChip(text: L.t("source.visit_note")); if let n = visit.number { SourceChip(text: L.t("source.rx", n)) } }
            Button { app.ask(L.t("visit.ask_q", Fmt.dayMonth(visit.createdAt))) } label: { Label("visit.ask", systemImage: "sparkles").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.secondary, fullWidth: true))
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
