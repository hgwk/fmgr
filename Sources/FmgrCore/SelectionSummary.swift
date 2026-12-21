import Foundation

/// Aggregated metadata for a single or multi-item selection, independent of AppKit.
public struct SelectionSummary: Equatable, Sendable {
    public let totalCount: Int
    public let fileCount: Int
    public let folderCount: Int
    public let totalFileBytes: Int64
    public let parentDirectoryPath: String?

    public init(
        totalCount: Int,
        fileCount: Int,
        folderCount: Int,
        totalFileBytes: Int64,
        parentDirectoryPath: String?
    ) {
        self.totalCount = totalCount
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.totalFileBytes = totalFileBytes
        self.parentDirectoryPath = parentDirectoryPath
    }

    public static func from(entries: [FileEntry]) -> SelectionSummary {
        var files = 0
        var folders = 0
        var bytes: Int64 = 0
        let parents = Set(entries.map { DirectoryHistory.parentPath(of: $0.path) ?? "/" })
        for entry in entries {
            if entry.isTraversableDirectory {
                folders += 1
            } else {
                files += 1
                bytes += entry.size ?? 0
            }
        }
        return SelectionSummary(
            totalCount: entries.count,
            fileCount: files,
            folderCount: folders,
            totalFileBytes: bytes,
            parentDirectoryPath: parents.count == 1 ? parents.first : nil
        )
    }

    public static func load(urls: [URL]) -> SelectionSummary {
        let fm = FileManager.default
        var files = 0
        var folders = 0
        var bytes: Int64 = 0
        var parents = Set<String>()
        for url in urls {
            let path = DirectoryHistory.normalize(url.path)
            parents.insert(DirectoryHistory.parentPath(of: path) ?? "/")
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey])
            let isDir = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
            if isDir {
                folders += 1
            } else {
                files += 1
                if let size = values?.fileSize {
                    bytes += Int64(size)
                } else if let attr = try? fm.attributesOfItem(atPath: path), let num = attr[.size] as? NSNumber {
                    bytes += num.int64Value
                }
            }
        }
        return SelectionSummary(
            totalCount: urls.count,
            fileCount: files,
            folderCount: folders,
            totalFileBytes: bytes,
            parentDirectoryPath: parents.count == 1 ? parents.first : nil
        )
    }
}
