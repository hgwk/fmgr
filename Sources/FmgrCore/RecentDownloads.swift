import Foundation

public struct DownloadItem: Equatable, Sendable {
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let modifiedAt: Date?

    public init(name: String, path: String, isDirectory: Bool, modifiedAt: Date?) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.modifiedAt = modifiedAt
    }
}

public enum RecentDownloads {
    public static var defaultDownloadsURL: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    public static func list(in directory: URL = defaultDownloadsURL, limit: Int = 5) -> [DownloadItem] {
        guard limit > 0 else { return [] }
        let fm = FileManager.default
        let resolvedDir = directory.resolvingSymlinksInPath()
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isHiddenKey,
            .addedToDirectoryDateKey,
            .contentModificationDateKey,
        ]
        guard let urls = try? fm.contentsOfDirectory(
            at: resolvedDir,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let keySet = Set(keys)
        var items: [(item: DownloadItem, sortDate: Date)] = []
        for url in urls {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || name == ".DS_Store" || name == ".localized" {
                continue
            }
            let values = try? url.resourceValues(forKeys: keySet)
            if values?.isHidden == true { continue }
            let sortDate = values?.addedToDirectoryDate ?? values?.contentModificationDate ?? .distantPast
            let logicalPath = DirectoryHistory.normalize(
                directory.appendingPathComponent(name).path
            )
            let isDirectory = values?.isDirectory ?? false
            items.append((
                DownloadItem(name: name, path: logicalPath, isDirectory: isDirectory, modifiedAt: sortDate == .distantPast ? nil : sortDate),
                sortDate
            ))
        }

        items.sort { lhs, rhs in
            if lhs.sortDate != rhs.sortDate {
                return lhs.sortDate > rhs.sortDate
            }
            return lhs.item.name.localizedStandardCompare(rhs.item.name) == .orderedAscending
        }
        return Array(items.prefix(limit).map(\.item))
    }
}
