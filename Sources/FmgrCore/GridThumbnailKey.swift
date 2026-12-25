import Foundation

public enum GridThumbnailKey {
    public static func make(path: String, modifiedAt: Date?, size: Int64?) -> String {
        "\(path)|\(modifiedAt?.timeIntervalSince1970 ?? 0)|\(size ?? -1)"
    }
}
