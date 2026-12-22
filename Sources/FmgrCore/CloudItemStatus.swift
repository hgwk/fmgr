import Darwin
import Foundation

public enum CloudItemStatus: String, Equatable, Hashable, Sendable {
    case local
    case cloudOnly
    case downloading
    case downloaded

    public static func detect(
        downloadingStatus: URLUbiquitousItemDownloadingStatus?,
        isDownloading: Bool,
        isDataless: Bool
    ) -> CloudItemStatus {
        if isDownloading {
            return .downloading
        }
        if downloadingStatus == .notDownloaded || isDataless {
            return .cloudOnly
        }
        if downloadingStatus == .downloaded || downloadingStatus == .current {
            return .downloaded
        }
        return .local
    }

    public static func isDataless(path: String) -> Bool {
        var st = stat()
        guard stat(path, &st) == 0 else { return false }
        return (st.st_flags & UInt32(SF_DATALESS)) != 0
    }

    public static func startDownload(at url: URL) throws {
        try FileManager.default.startDownloadingUbiquitousItem(at: url.resolvingSymlinksInPath())
    }
}
