import Foundation

public struct FileMetadata: Equatable, Sendable {
    public let url: URL
    public let name: String
    public let path: String
    public let kind: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isSymlink: Bool
    public let symlinkTarget: String?
    public let sizeBytes: Int64?
    public let childCount: Int?
    public let visibleChildCount: Int?
    public let hiddenChildCount: Int?
    public let createdAt: Date?
    public let modifiedAt: Date?
    public let lastAccessedAt: Date?
    public let posixPermissions: String?

    public init(
        url: URL,
        name: String,
        path: String,
        kind: String,
        isDirectory: Bool,
        isPackage: Bool,
        isSymlink: Bool,
        symlinkTarget: String?,
        sizeBytes: Int64?,
        childCount: Int?,
        visibleChildCount: Int? = nil,
        hiddenChildCount: Int? = nil,
        createdAt: Date?,
        modifiedAt: Date?,
        lastAccessedAt: Date?,
        posixPermissions: String?
    ) {
        self.url = url
        self.name = name
        self.path = path
        self.kind = kind
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isSymlink = isSymlink
        self.symlinkTarget = symlinkTarget
        self.sizeBytes = sizeBytes
        self.childCount = childCount
        self.visibleChildCount = visibleChildCount
        self.hiddenChildCount = hiddenChildCount
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.lastAccessedAt = lastAccessedAt
        self.posixPermissions = posixPermissions
    }

    public var isTraversableDirectory: Bool {
        isDirectory && !isPackage
    }

    public static func load(for url: URL) -> FileMetadata {
        let fm = FileManager.default
        let normalizedPath = DirectoryHistory.normalize(url.path)
        let normalizedURL = URL(fileURLWithPath: normalizedPath)
        let keys: Set<URLResourceKey> = [
            .nameKey,
            .isDirectoryKey,
            .isPackageKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .creationDateKey,
            .contentModificationDateKey,
            .contentAccessDateKey,
            .localizedTypeDescriptionKey,
        ]
        let values = try? normalizedURL.resourceValues(forKeys: keys)
        let attrs = try? fm.attributesOfItem(atPath: normalizedPath)

        let name = values?.name ?? DirectoryHistory.displayTitle(for: normalizedPath)
        let isSymlink = values?.isSymbolicLink ?? ((attrs?[.type] as? FileAttributeType) == .typeSymbolicLink)
        var isDirectory = values?.isDirectory ?? false
        let isPackage = values?.isPackage ?? false
        let symlinkTarget: String? = isSymlink ? (try? fm.destinationOfSymbolicLink(atPath: normalizedPath)) : nil

        if isSymlink && !isDirectory {
            var targetIsDir: ObjCBool = false
            if fm.fileExists(atPath: normalizedPath, isDirectory: &targetIsDir) {
                isDirectory = targetIsDir.boolValue
            }
        }

        let traversable = isDirectory && !isPackage
        let sizeBytes: Int64?
        let childCount: Int?
        let visibleChildCount: Int?
        let hiddenChildCount: Int?
        if traversable {
            sizeBytes = nil
            if let children = try? fm.contentsOfDirectory(
                at: normalizedURL.resolvingSymlinksInPath(),
                includingPropertiesForKeys: [.isHiddenKey],
                options: []
            ) {
                var visible = 0
                var hidden = 0
                for child in children {
                    let isHiddenFlag = (try? child.resourceValues(forKeys: [.isHiddenKey]))?.isHidden ?? false
                    if isHiddenFlag || child.lastPathComponent.hasPrefix(".") {
                        hidden += 1
                    } else {
                        visible += 1
                    }
                }
                visibleChildCount = visible
                hiddenChildCount = hidden
                childCount = visible + hidden
            } else {
                visibleChildCount = nil
                hiddenChildCount = nil
                childCount = nil
            }
        } else {
            sizeBytes = values?.fileSize.map(Int64.init)
                ?? (attrs?[.size] as? NSNumber)?.int64Value
            childCount = nil
            visibleChildCount = nil
            hiddenChildCount = nil
        }

        let kind: String
        if let localized = values?.localizedTypeDescription, !localized.isEmpty {
            kind = localized
        } else if traversable {
            kind = "Folder"
        } else {
            let ext = normalizedURL.pathExtension.uppercased()
            kind = ext.isEmpty ? "Document" : "\(ext) File"
        }

        let createdAt = values?.creationDate ?? (attrs?[.creationDate] as? Date)
        let modifiedAt = values?.contentModificationDate ?? (attrs?[.modificationDate] as? Date)
        let lastAccessedAt = values?.contentAccessDate
        let posixPermissions = (attrs?[.posixPermissions] as? NSNumber)
            .map { formatPOSIXPermissions($0.intValue) }

        return FileMetadata(
            url: normalizedURL,
            name: name,
            path: normalizedPath,
            kind: kind,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isSymlink: isSymlink,
            symlinkTarget: symlinkTarget,
            sizeBytes: sizeBytes,
            childCount: childCount,
            visibleChildCount: visibleChildCount,
            hiddenChildCount: hiddenChildCount,
            createdAt: createdAt,
            modifiedAt: modifiedAt,
            lastAccessedAt: lastAccessedAt,
            posixPermissions: posixPermissions
        )
    }

    public static func formatPOSIXPermissions(_ rawMode: Int) -> String {
        let mode = rawMode & 0o777
        let chars: [Character] = [
            (mode & 0o400) != 0 ? "r" : "-",
            (mode & 0o200) != 0 ? "w" : "-",
            (mode & 0o100) != 0 ? "x" : "-",
            (mode & 0o040) != 0 ? "r" : "-",
            (mode & 0o020) != 0 ? "w" : "-",
            (mode & 0o010) != 0 ? "x" : "-",
            (mode & 0o004) != 0 ? "r" : "-",
            (mode & 0o002) != 0 ? "w" : "-",
            (mode & 0o001) != 0 ? "x" : "-",
        ]
        let octal = String(mode, radix: 8)
        let padded = String(repeating: "0", count: max(0, 3 - octal.count)) + octal
        return "\(String(chars)) (\(padded))"
    }
}
