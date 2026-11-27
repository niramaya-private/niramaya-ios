import SwiftUI

/// What the person has typed so far. Nothing here judges a value: each field is sent to the API on its own and the
/// API's answer (a stable error code) becomes the message under that field.
@Observable @MainActor
final class ProfileDraft {
    var name = ""
    var ageText = ""
    var sex: String?
    var heightText = ""
    var weightText = ""
    var errors: [String: LocalizedStringKey] = [:]
    var busy = false
    var banner: String?

    init(_ p: PatientProfile? = nil) {
        guard let p else { return }
        name = p.name ?? ""
        ageText = p.age.map(String.init) ?? ""
        sex = p.sex
        heightText = p.heightCm.map { Self.fmt($0) } ?? ""
        weightText = p.weightKg.map { Self.fmt($0) } ?? ""
    }

    static func fmt(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }
    private static func num(_ s: String) -> Double { Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0 }

    /// Sends one field. An empty or unreadable field is sent as 0 or an empty choice so the API says it is missing.
    private func send(_ field: String, _ patch: ProfilePatch, _ store: ProfileStore) async -> Bool {
        do { try await store.patch(patch); errors[field] = nil; return true }
        catch let e as APIError where e.status == 422 { let key = "error." + e.code; errors[field] = LocalizedStringKey(key); return false }
        catch { banner = friendlyError(error); return false }
    }

    func saveAbout(_ store: ProfileStore, session: Session) async -> Bool {
        busy = true; banner = nil; defer { busy = false }
        var ok = await send("name", ProfilePatch(name: name), store)
        if ok { session.setName(name.trimmingCharacters(in: .whitespaces)) }
        ok = await send("age", ProfilePatch(age: Int(ageText.trimmingCharacters(in: .whitespaces)) ?? 0), store) && ok
        ok = await send("sex", ProfilePatch(sex: sex ?? ""), store) && ok
        return ok && banner == nil
    }

    func saveBody(_ store: ProfileStore) async -> Bool {
        busy = true; banner = nil; defer { busy = false }
        var ok = await send("height", ProfilePatch(heightCm: Self.num(heightText)), store)
        ok = await send("weight", ProfilePatch(weightKg: Self.num(weightText)), store) && ok
        return ok && banner == nil
    }
}

// MARK: - About you

struct AboutForm: View {
    @Bindable var draft: ProfileDraft
    private let sexes: [(String, LocalizedStringKey)] = [("female", "sex.female"), ("male", "sex.male"), ("other", "sex.other"), ("unspecified", "sex.unspecified")]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Field(label: "onboarding.name", text: $draft.name, prompt: "onboarding.name.prompt", error: draft.errors["name"], id: "name")
                .textContentType(.name)
            Field(label: "onboarding.age", text: $draft.ageText, prompt: "onboarding.age.prompt", mono: true, keyboard: .numberPad, error: draft.errors["age"], unit: L.t("onboarding.years"), id: "age")
            VStack(alignment: .leading, spacing: 8) {
                Text("onboarding.gender").font(.ui(13.5, .uiStrong, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(sexes, id: \.0) { value, key in
                        let on = draft.sex == value
                        Button { Haptic.selection(); draft.sex = value; draft.errors["sex"] = nil } label: {
                            Text(key).font(.ui(15, .uiStrong, relativeTo: .body))
                                .foregroundStyle(on ? NirColor.background : NirColor.ink)
                                .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(on ? NirColor.ink : NirColor.surface, in: RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous).strokeBorder(on ? NirColor.ink : NirColor.line, lineWidth: 1))
                                .contentShape(RoundedRectangle(cornerRadius: NirRadius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("sex-\(value)")
                    }
                }
                if let e = draft.errors["sex"] {
                    Label { Text(e) } icon: { Image(systemName: "exclamationmark.circle.fill") }
                        .font(.ui(13.5, relativeTo: .footnote)).foregroundStyle(NirColor.ink)
                }
            }
        }
    }
}

// MARK: - Body

/// A number you can type, with a slider under it. The slider only helps; the API checks the number.
struct FigureInput: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    var error: LocalizedStringKey?
    let id: String

    private var value: Double {
        let v = Double(text.replacingOccurrences(of: ",", with: ".")) ?? (range.lowerBound + range.upperBound) / 2
        return min(max(v, range.lowerBound), range.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Field(label: label, text: $text, prompt: "onboarding.figure.prompt", mono: true, keyboard: .decimalPad, error: error, unit: unit, id: id)
            Slider(value: Binding(get: { value }, set: { text = ProfileDraft.fmt($0) }), in: range, step: step)
                .tint(NirColor.ink)
                .frame(minHeight: 44)
                .accessibilityLabel(Text(label))
                .accessibilityIdentifier("\(id)-slider")
        }
    }
}

struct BodyForm: View {
    @Bindable var draft: ProfileDraft
    let bmi: PatientProfile.BMI?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FigureInput(label: "onboarding.height", text: $draft.heightText, range: 100...220, step: 1, unit: "cm", error: draft.errors["height"], id: "height")
            FigureInput(label: "onboarding.weight", text: $draft.weightText, range: 20...200, step: 0.5, unit: "kg", error: draft.errors["weight"], id: "weight")
            BMIPanel(bmi: bmi)
        }
    }
}

/// The number comes from the API. Without both figures it is Unknown, a dash, never a made up value.
struct BMIPanel: View {
    let bmi: PatientProfile.BMI?
    var body: some View {
        KitPanel(padding: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("onboarding.bmi").nirType(NirType.dataCaption).foregroundStyle(NirColor.dim)
                    Text(verbatim: bmi.map { String(format: "%.1f", $0.value) } ?? "\u{2013}").font(.figure(28, relativeTo: .title)).foregroundStyle(NirColor.ink)
                }
                Spacer(minLength: 0)
                if let bmi { TagChip(text: Text(LocalizedStringKey("bmi.band." + bmi.band))) } else { StateChip(.unknown) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bmi")
    }
}

// MARK: - Illustration

/// A big picture, six to choose from, and a shuffle. The six belong to the group the API picked for the answers.
struct AvatarChooser: View {
    let group: String
    @Binding var seed: String?

    private var current: AvatarKey { AvatarKey(seed) ?? AvatarKey(group: group, n: 1) }
    private var options: [AvatarKey] { (1...6).map { AvatarKey(group: group, n: $0) } }

    var body: some View {
        VStack(spacing: 16) {
            Image(current.asset).resizable().scaledToFit()
                .frame(maxWidth: .infinity).frame(height: 230)
                .id(current.asset)
                .transition(.opacity)
                .padding(20)
                .background(NirColor.wash, in: RoundedRectangle(cornerRadius: NirRadius.panel, style: .continuous))
            .animation(.easeOut(duration: 0.16), value: current)
            .accessibilityIdentifier("avatar-big")
            .accessibilityLabel(Text("onboarding.illustration.a11y"))
            HStack(spacing: 8) {
                ForEach(options, id: \.n) { k in
                    let on = k == current
                    Button { Haptic.selection(); seed = k.seed } label: {
                        Image(k.asset).resizable().scaledToFit().padding(2)
                            .background(k.fill, in: Circle()).clipShape(Circle())
                            .overlay(Circle().strokeBorder(NirColor.ink, lineWidth: on ? 2.5 : 1))
                            .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(L.t("onboarding.illustration.option", k.n)))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Button {
                Haptic.light()
                let rest = options.filter { $0 != current }
                seed = (rest.randomElement() ?? current).seed
            } label: { Label("onboarding.shuffle", systemImage: "shuffle").frame(maxWidth: .infinity) }
                .buttonStyle(.kit(.secondary, fullWidth: true))
                .accessibilityIdentifier("shuffle")
        }
    }
}
