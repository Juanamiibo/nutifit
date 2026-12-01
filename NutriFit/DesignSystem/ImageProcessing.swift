import UIKit

enum ImageProcessing {
    /// Re-encodes a photo as JPEG no larger than `maxDimension` points on its long
    /// side, so recipe photos stay small in the library (and later in iCloud Drive).
    static func downscaledJPEG(from data: Data, maxDimension: CGFloat = 1600, quality: CGFloat = 0.8) -> Data? {
        guard let image = UIImage(data: data) else {
            return nil
        }
        let longSide = max(image.size.width, image.size.height)
        let scale = longSide > maxDimension ? maxDimension / longSide : 1
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}
