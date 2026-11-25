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
        SheetScaffold(title: "docs.add") {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 360).clipShape(RoundedRectangle(cornerRadius: Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.line)).accessibilityLabel(Text("docs.preview"))
                Button { Task { await use(image) } } label: { Text("docs.use_photo") }.buttonStyle(.primary)
                Button { self.image = nil } label: { Text("docs.retake") }.buttonStyle(.secondary)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.neem300, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    VStack(spacing: Space.s) {
                        Image(systemName: "doc.viewfinder").font(.system(size: 36)).foregroundStyle(Color.accentText)
                        Text("docs.guide").font(.bodyUI).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    }.padding(Space.l)
                }.frame(height: 200).accessibilityElement(children: .combine)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { camera = true } label: { Label("docs.take_photo", systemImage: "camera") }.buttonStyle(.primary)
                }
                PhotosPicker(selection: $picked, matching: .images) { Label("docs.choose_photo", systemImage: "photo.on.rectangle") }.buttonStyle(.secondary)
                Button { importing = true } label: { Label("docs.choose_file", systemImage: "doc") }.buttonStyle(.secondary)
                Text("docs.note").font(.ui(13, relativeTo: .footnote)).foregroundStyle(Color.muted)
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
            if case .success(let u) = r { Task { await vm.upload(u); dismiss() } }
        }
    }

    private func use(_ img: UIImage) async {
        guard let d = img.jpegData(compressionQuality: 0.8) else { return }
        dismiss()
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
        SheetScaffold(title: titleKey) {
            Notice("safety.draft_notice", severity: .info)
            if let error { Notice(verbatim: error, severity: .check) }
            switch kind {
            case .medicine:
                Field(label: "add.medicine_name", text: $name, id: "add-name")
                Field(label: "add.dose", text: $dose, mono: true, id: "add-dose")
                Stepper(value: $perDay, in: 1...4) { Text(L.t("add.per_day_n", perDay)).font(.bodyUI) }.frame(minHeight: Space.rowMin)
            case .allergy:
                Field(label: "add.allergy_name", text: $name, id: "add-name")
                Field(label: "add.reaction", text: $detail)
                Segments(options: [("mild", "severity.mild"), ("moderate", "severity.moderate"), ("severe", "severity.severe")], selection: $severity)
            case .condition:
                Field(label: "add.condition_name", text: $name, id: "add-name")
            case .area, .implant:
                Picker("safety.area", selection: $area) { ForEach(Self.areas, id: \.self) { Text(LocalizedStringKey("area.\($0)")).tag($0) } }
                    .pickerStyle(.menu).frame(minHeight: Space.rowMin, alignment: .leading)
                Segments(options: [("left", "side.left"), ("right", "side.right"), ("both", "side.both")], selection: $side)
                Field(label: "add.note", text: $detail)
            }
            Button { Task { await save() } } label: { Text("common.save") }.buttonStyle(.primary).disabled(!valid || busy).accessibilityIdentifier("add-save")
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
