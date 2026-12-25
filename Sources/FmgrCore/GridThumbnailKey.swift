import Foundation

public enum GridThumbnailKey {
    public static func make(path: String, modifiedAt: Date?, size: Int64?) -> String {
        "\(path)|\(modifiedAt?.timeIntervalSince1970 ?? 0)|\(size ?? -1)"
    }

    public static func aspectFitSize(imageSize: CGSize, maxBox: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0,
              maxBox.width > 0, maxBox.height > 0 else {
            return maxBox
        }
        let scale = min(maxBox.width / imageSize.width, maxBox.height / imageSize.height)
        return CGSize(
            width: max(1, (imageSize.width * scale).rounded()),
            height: max(1, (imageSize.height * scale).rounded())
        )
    }
}
