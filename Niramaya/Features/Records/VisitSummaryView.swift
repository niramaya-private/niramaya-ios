import SwiftUI

struct VisitSummaryView: View {
    let visit: VisitSummary
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var english = false
    @State private var engine = NirmayaMascotEngine()

    private var lines: [String] { english ? (visit.linesEnglish ?? visit.lines) : visit.lines }

    var body: some View {
        ScreenScroll(spacing: 16) {
            KitPageTitle(verbatim: L.t("visit.on", Fmt.dayMonth(visit.createdAt)), meta: visit.number.map { L.t("visit.rx_number", $0) })
            HStack(spacing: 8) {
                StateChip(.confirmed, "visit.signed_by_doctor")
                if visit.machineTranslated && !english { StateChip(.draft, "visit.machine_chip") }
            }
            if visit.machineTranslated, let en = visit.linesEnglish, !en.isEmpty {
                Segments(options: [(false, LocalizedStringKey(Config.languages.first { $0.code == visit.language }?.name ?? visit.language)), (true, "English")], selection: $english)
            }
            Card {
                Text("visit.found").font(.ui(13, .uiMedium)).foregroundStyle(NirColor.dim2)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(verbatim: l).font(.ui(15)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                }
                if let meds = visit.medicines, !meds.isEmpty {
                    KitHairline()
                    Text("visit.medicines").font(.ui(13, .uiMedium)).foregroundStyle(NirColor.dim2)
                    ForEach(Array(meds.enumerated()), id: \.offset) { _, m in Text(verbatim: "\(m.name ?? "") \(m.doseText ?? "")").font(.figure(16, relativeTo: .body)).foregroundStyle(NirColor.ink) }
                }
                HStack { SourceChip(text: L.t("source.visit_note")); if let n = visit.number { SourceChip(text: L.t("source.rx", n)) } }
            }
            if visit.machineTranslated && !english { Notice("visit.machine_warning", severity: .info) }
            Button { app.askPrefill = L.t("visit.ask_q", Fmt.dayMonth(visit.createdAt)); app.tab = 2 } label: {
                HStack(spacing: 8) { NirmayaMascotView(size: 26, engine: engine) { OrbSignal() }.frame(width: 30, height: 30); Text("visit.ask") }
            }.buttonStyle(.kit(.primary, fullWidth: true))
        }
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
}
