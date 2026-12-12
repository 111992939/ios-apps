import SwiftUI
import UIKit

/// 相机拍照取图，自动压缩到长边 1280
struct CameraPicker: UIViewControllerRepresentable {
    @Binding var imageData: Data?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera)
            ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coord { Coord(self) }

    final class Coord: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.imageData = Self.shrink(img)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }

        static func shrink(_ img: UIImage, maxDim: CGFloat = 1280) -> Data? {
            let w = img.size.width, h = img.size.height
            if max(w, h) <= maxDim {
                return img.jpegData(compressionQuality: 0.72)
            }
            let scale = maxDim / max(w, h)
            let size = CGSize(width: w * scale, height: h * scale)
            let f = UIGraphicsImageRenderer(size: size)
            let out = f.image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
            return out.jpegData(compressionQuality: 0.72)
        }
    }
}
