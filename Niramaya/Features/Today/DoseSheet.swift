import SwiftUI

/// One dose in the shared bottom sheet: what it is, when, its state, and the three things you can do with it.
/// Take and skip go through the same store calls the Today buttons use (undo window, offline queue).
struct DoseSheet: View {
    let dose: Dose
    @Environment(DoseStore.self) private var doses
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    private var status: String { doses.status(dose) }
    private var open: Bool { status == "pending" || status == "missed" }
    private var note: String? { doses.meds.first { $0.id == dose.medicationId }?.instructions }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Label { Text("home.kind.dose").font(.ui(12, .uiStrong, relativeTo: .caption)).tracking(0.6).textCase(.uppercase) } icon: { Image(systemName: "pills").font(.system(size: 11, weight: .semibold)) }
                    .foregroundStyle(NirColor.dim)
                Text(verbatim: dose.name).font(.display(30, relativeTo: .title)).tracking(-0.4).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                Text(verbatim: dose.doseText).font(.ui(17, .uiMedium, relativeTo: .body)).foregroundStyle(NirColor.dim2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                stateChip
                Text(verbatim: Fmt.time(dose.scheduledAt)).font(.nir(.mono, size: 15, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2)
            }
            if let note, !note.isEmpty {
                Text(verbatim: note).font(.ui(15, relativeTo: .subheadline)).foregroundStyle(NirColor.ink).fixedSize(horizontal: false, vertical: true)
                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.tile, style: .continuous))
            }
            if open {
                VStack(spacing: 10) {
                    Button { doses.markTaken(dose, toasts: toasts); dismiss() } label: { Label("home.take_now", systemImage: "checkmark").frame(maxWidth: .infinity) }
                        .buttonStyle(.kit(.primary, fullWidth: true)).accessibilityIdentifier("sheet-take")
                    AdaptiveStack(spacing: 10) {
                        Button { Task { await doses.markSkipped(dose, toasts: toasts) }; dismiss() } label: { Text("today.skip").frame(maxWidth: .infinity) }
                            .buttonStyle(.kit(.secondary, fullWidth: true)).accessibilityIdentifier("sheet-skip")
                        Button { doses.snooze(dose, toasts: toasts); dismiss() } label: { Text("today.snooze").frame(maxWidth: .infinity) }
                            .buttonStyle(.kit(.secondary, fullWidth: true))
                    }
                }
            }
        }
        .padding(.horizontal, KitLayout.gutter)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nirSheetFit()
    }

    /// Taken is solid. Missed, skipped and later are dashed: not done is never drawn as done.
    @ViewBuilder private var stateChip: some View {
        let key: LocalizedStringKey = status == "taken" ? "dose.taken" : status == "skipped" ? "dose.skipped" : status == "missed" ? "dose.missed" : "dose.later"
        if status == "taken" {
            Text(key).font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.onAccent)
                .padding(.horizontal, 12).frame(minHeight: 28).background(NirColor.accent, in: Capsule())
        } else {
            Text(key).font(.ui(13, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                .padding(.horizontal, 12).frame(minHeight: 28)
                .overlay(Capsule().strokeBorder(NirColor.dim, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3])))
        }
    }
}
