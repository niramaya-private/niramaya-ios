import SwiftUI
import CoreImage.CIFilterBuiltins

/// A QR code of a string, drawn crisp at any size, black on white so every scanner reads it.
struct QRImage: View {
    let text: String
    var body: some View {
        if let img = Self.render(text) {
            Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
        } else {
            Image(systemName: "qrcode").resizable().scaledToFit().foregroundStyle(NirColor.dim)
        }
    }

    static func render(_ s: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(s.utf8); f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)), let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
