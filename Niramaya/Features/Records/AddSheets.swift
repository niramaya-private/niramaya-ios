import SwiftUI
import PhotosUI
import VisionKit
import UniformTypeIdentifiers

/// Camera guide, then capture, preview and Use photo. Falls back to the photo library and files where there is no camera (the simulator).
struct AddDocumentSheet: View {
    var vm: RecordsVM
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var camera = false
    @State private var importing = false

    var body: some View {
        NirSheet(title: "docs.add") {
            if vm.stage != .idle { progressView }
            else if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 360).clipShape(RoundedRectangle(cornerRadius: NirRadius.sm))
                    .overlay(RoundedRectangle(cornerRadius: NirRadius.sm).strokeBorder(NirColor.rule)).accessibilityLabel(Text("docs.preview"))
                Button { Task { await use(image) } } label: { Text("docs.use_photo") }.buttonStyle(.kit(.primary, fullWidth: true))
                Button { self.image = nil } label: { Text("docs.retake") }.buttonStyle(.kit(.secondary, fullWidth: true))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: NirRadius.sm).strokeBorder(NirColor.line, style: StrokeStyle(lineWidth: 1.5, dash: [8, 6]))
                    VStack(spacing: 8) {
                        Image(systemName: "doc.viewfinder").font(.system(size: 36)).foregroundStyle(NirColor.ink)
                        Text("docs.guide").font(.ui(15)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
                    }.padding(16)
                }.frame(height: 200).accessibilityElement(children: .combine)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("docs.take_photo", systemImage: "camera") }.buttonStyle(.kit(.primary, fullWidth: true))
                }
                PhotosPicker(selection: $picked, matching: .images) { Label("docs.choose_photo", systemImage: "photo.on.rectangle") }.buttonStyle(.kit(.secondary, fullWidth: true))
                Button { importing = true } label: { Label("docs.choose_file", systemImage: "doc") }.buttonStyle(.kit(.secondary, fullWidth: true))
                Text("docs.note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(NirColor.dim2)
            }
        }
        .onChange(of: picked) { _, item in
            Task { if let d = try? await item?.loadTransferable(type: Data.self), let img = UIImage(data: d) { image = img } }
        }
        .fullScreenCover(isPresented: $camera) {
            if VNDocumentCameraViewController.isSupported {
                DocumentScanner { image = $0; camera = false } onCancel: { camera = false }.ignoresSafeArea()
            } else {
                CameraPicker { image = $0; camera = false } onCancel: { camera = false }.ignoresSafeArea()
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .jpeg, .png, .plainText]) { r in
            if case .success(let u) = r { Task { await vm.upload(u) } }
        }
    }

    private var steps: [StepperStep] {
        let c = L.t("docs.step.choose"), u = L.t("docs.step.uploading"), r = L.t("docs.step.reading"), d = L.t("docs.step.done")
        switch vm.stage {
        case .uploading: return [.init(label: c, state: .done), .init(label: u, state: .current), .init(label: r, state: .todo), .init(label: d, state: .todo)]
        case .reading: return [.init(label: c, state: .done), .init(label: u, state: .done), .init(label: r, state: .current), .init(label: d, state: .todo)]
        case .done: return [.init(label: c, state: .done), .init(label: u, state: .done), .init(label: r, state: .done), .init(label: d, state: .done)]
        default: return [.init(label: c, state: .done), .init(label: u, state: .done), .init(label: r, state: .stopped), .init(label: d, state: .stopped)]
        }
    }

    /// The upload as steps with a bar, then a tick. What the API read stays a Draft until a clinician confirms it.
    private var progressView: some View {
        VStack(spacing: 18) {
            if vm.stage == .done {
                ZStack {
                    Circle().fill(NirColor.accent).frame(width: 84, height: 84)
                    CheckStroke().stroke(NirColor.onAccent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)).frame(width: 36, height: 27)
                }.transition(.scale(scale: 0.4).combined(with: .opacity))
                Text("docs.done.title").font(.display(24, relativeTo: .title2)).foregroundStyle(NirColor.ink)
                StateChip(.draft, "docs.read_draft")
                Text("docs.done.note").font(.ui(14.5, relativeTo: .subheadline)).foregroundStyle(NirColor.dim2).multilineTextAlignment(.center)
                Button { vm.stage = .idle; dismiss() } label: { Text("common.done").frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true))
            } else if vm.stage == .failed {
                Notice("docs.failed", severity: .info)
                StatusStepper(steps: steps)
                Button { vm.stage = .idle } label: { Text("common.retry").frame(maxWidth: .infinity) }.buttonStyle(.kit(.primary, fullWidth: true))
            } else {
                StatusStepper(steps: steps)
                ProgressView(value: vm.stage == .reading ? nil : vm.progress).tint(NirColor.accent)
                Text(vm.stage == .reading ? "docs.step.reading" : "docs.step.uploading").font(.ui(15, .uiMedium, relativeTo: .callout)).foregroundStyle(NirColor.ink)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .animation(.nirSpring(duration: 0.4, bounce: 0.2), value: vm.stage)
        .accessibilityElement(children: .contain)
    }

    private func use(_ img: UIImage) async {
        guard let d = img.jpegData(compressionQuality: 0.8) else { return }
        await vm.upload(data: d, filename: "photo-\(Int(Date().timeIntervalSince1970)).jpg", mime: "image/jpeg")
    }
}

/// Apple's document scanner: it finds the page edges and corrects the angle, so reports come out flat and readable. Only the first page is used.
struct DocumentScanner: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    var onCancel: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let v = VNDocumentCameraViewController(); v.delegate = context.coordinator; return v
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentScanner
        init(_ p: DocumentScanner) { parent = p }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount > 0 { parent.onImage(scan.imageOfPage(at: 0)) } else { parent.onCancel() }
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { parent.onCancel() }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { parent.onCancel() }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    var onCancel: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let i = info[.originalImage] as? UIImage { parent.onImage(i) } else { parent.onCancel() }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.onCancel() }
    }
}

/// Add an allergy, condition or medicine, or mark where it hurts. Everything added here is a Draft until a clinician confirms it.
struct AddEntrySheet: View {
    enum Kind: String, Identifiable { case allergy, condition, medicine, area, implant; var id: String { rawValue } }
    let kind: Kind
    var done: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var detail = ""
    @State private var severity = "moderate"
    @State private var dose = ""
    @State private var perDay = 1
    @State private var area = "knee"
    @State private var side = "left"
    @State private var error: String?
    @State private var busy = false

    private static let areas = ["head", "eye", "ear", "neck", "chest", "heart", "abdomen", "back", "shoulder", "arm", "elbow", "wrist", "hand", "hip", "thigh", "knee", "leg", "ankle", "foot", "skin", "other"]

    private var titleKey: LocalizedStringKey {
        switch kind { case .medicine: "meds.add"; case .allergy: "safety.add_allergy"; case .condition: "safety.add_condition"; case .area: "safety.add_area"; case .implant: "safety.add_implant" }
    }

    var body: some View {
        NirSheet(title: titleKey) {
            Notice("safety.draft_notice", severity: .info)
            if let error { Notice(verbatim: error, severity: .info) }
            switch kind {
            case .medicine:
                Field(label: "add.medicine_name", text: $name, id: "add-name")
                Field(label: "add.dose", text: $dose, mono: true, id: "add-dose")
                Stepper(value: $perDay, in: 1...4) { Text(L.plural("add.per_day_n", perDay)).font(.ui(15)) }.frame(minHeight: 56)
            case .allergy:
                Field(label: "add.allergy_name", text: $name, id: "add-name")
                Field(label: "add.reaction", text: $detail)
                Segments(options: [("mild", "severity.mild"), ("moderate", "severity.moderate"), ("severe", "severity.severe")], selection: $severity)
            case .condition:
                Field(label: "add.condition_name", text: $name, id: "add-name")
            case .area, .implant:
                Picker("safety.area", selection: $area) { ForEach(Self.areas, id: \.self) { Text(LocalizedStringKey("area." + $0)).tag($0) } }
                    .pickerStyle(.menu).frame(minHeight: 56, alignment: .leading).tint(NirColor.ink)
                Segments(options: [("left", "side.left"), ("right", "side.right"), ("both", "side.both")], selection: $side)
                Field(label: "add.note", text: $detail)
            }
            Button { Task { await save() } } label: { Text("common.save") }.buttonStyle(.kit(.primary, fullWidth: true)).disabled(!valid || busy).accessibilityIdentifier("add-save")
        }
    }

    private var valid: Bool {
        switch kind {
        case .medicine: name.trimmingCharacters(in: .whitespaces).count >= 2 && !dose.isEmpty
        case .allergy, .condition: name.trimmingCharacters(in: .whitespaces).count >= 2
        default: true
        }
    }

    private func save() async {
        busy = true; defer { busy = false }
        let times = [["08:00"], ["08:00", "20:00"], ["08:00", "14:00", "20:00"], ["07:00", "12:00", "17:00", "22:00"]][perDay - 1]
        do {
            switch kind {
            case .allergy: try await APIClient.shared.fire("POST", "/api/patients/me/allergies", body: ["substance": name, "reaction": detail.isEmpty ? nil : detail, "severity": severity] as [String: String?])
            case .condition: try await APIClient.shared.fire("POST", "/api/patients/me/conditions", body: ["name": name])
            case .medicine: try await APIClient.shared.fire("POST", "/api/patients/me/medications", body: MedBody(name: name, dose_text: dose, times: times))
            case .area, .implant:
                try await APIClient.shared.fire("POST", "/api/patients/me/body-areas", body: AreaBody(area: area, side: side, status: kind == .implant ? "implant" : "unwell", note: detail.isEmpty ? nil : detail))
            }
            Haptic.success()
            await done(); dismiss()
        } catch { self.error = (error as? APIError).map { L.error($0.code, fallback: $0.message) } ?? error.localizedDescription }
    }
    private struct MedBody: Encodable { let name: String; let dose_text: String; let times: [String] }
    private struct AreaBody: Encodable { let area: String; let side: String; let status: String; let note: String? }
}
