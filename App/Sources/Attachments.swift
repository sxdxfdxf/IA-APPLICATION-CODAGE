import PhotosUI
import SwiftUI
import UIKit

/// An image the user attaches to a request (a sketch, a screenshot to imitate…).
struct ImageAttachment: Equatable {
    let thumbnail: UIImage
    let base64: String

    /// Downscales and re-encodes the picked image so the request stays light.
    static func prepare(_ data: Data) -> ImageAttachment? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = longest > 1568 ? 1568 / longest : 1
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.82) else { return nil }
        let thumbnail = resized.preparingThumbnail(of: CGSize(width: 160, height: 160)) ?? resized
        return ImageAttachment(thumbnail: thumbnail, base64: jpeg.base64EncodedString())
    }
}

/// A button that picks an image from the photo library.
struct AttachmentPicker: View {
    @Binding var attachment: ImageAttachment?
    @State private var selection: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $selection, matching: .images, photoLibrary: .shared()) {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Joindre une image")
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let prepared = ImageAttachment.prepare(data) {
                    attachment = prepared
                }
                selection = nil
            }
        }
    }
}

/// The small preview of an attached image, with a remove button.
struct AttachmentChip: View {
    let attachment: ImageAttachment
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(uiImage: attachment.thumbnail)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text("Image jointe")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.tertiary)
            }
            .accessibilityLabel("Retirer l'image")
        }
        .padding(.vertical, 6)
        .padding(.leading, 6)
        .padding(.trailing, 10)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The round gradient button that sends a request.
struct SendButton: View {
    var isEnabled: Bool
    var size: CGFloat = 40
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(isEnabled ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Color(uiColor: .systemGray4)))
                )
        }
        .disabled(!isEnabled)
        .accessibilityIdentifier("sendButton")
        .accessibilityLabel("Envoyer")
    }
}
