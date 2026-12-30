import Darwin
import Foundation

public enum FileOperationError: Error, LocalizedError, Equatable, Sendable {
    case invalidName(String)
    case directoryNotFound(String)
    case sourceNotFound(String)
    case alreadyExists(String)
    case cannotMoveIntoSelf(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidName(name):
            return "Invalid name: \"\(name)\""
        case let .directoryNotFound(path):
            return "Folder not found: \(path)"
        case let .sourceNotFound(path):
            return "Item not found: \(path)"
        case let .alreadyExists(name):
            return "An item named \"\(name)\" already exists."
        case let .cannotMoveIntoSelf(path):
            return "Cannot move or copy a folder into itself: \(path)"
        }
    }
}

/// Detects renames such as `foo.txt` -> `Foo.txt`, where a case-insensitive volume reports the source as its own collision.
enum CaseOnlyRename {
    /// Both the folded path and the inode must match, so two distinct hard links still count as a collision.
    static func matches(_ source: URL, _ destination: URL) -> Bool {
        guard source.path != destination.path, foldedPath(source) == foldedPath(destination) else { return false }
        var from = stat()
        var to = stat()
        guard lstat(source.path, &from) == 0, lstat(destination.path, &to) == 0 else { return false }
        return from.st_dev == to.st_dev && from.st_ino == to.st_ino
    }

    static func moveItem(at source: URL, to destination: URL) throws {
        guard matches(source, destination) else {
            try FileManager.default.moveItem(at: source, to: destination)
            return
        }
        guard Darwin.rename(source.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func foldedPath(_ url: URL) -> String {
        url.path.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }
}

public protocol FileSystemEngine: Sendable {
    func contents(of directory: URL, includeHidden: Bool) throws -> [FileEntry]
    func directoryExists(at url: URL) -> Bool
    func itemExists(at url: URL) -> Bool
    func childDirectories(of directory: URL, includeHidden: Bool) throws -> [URL]
    func createFolder(named name: String, in directory: URL) throws -> URL
    func renameItem(at url: URL, to newName: String) throws -> URL
    func trashItem(at url: URL) throws -> URL?
    func copyItem(at source: URL, toDirectory destination: URL) throws -> URL
    func moveItem(at source: URL, toDirectory destination: URL) throws -> URL
}

public struct LocalFileSystemEngine: FileSystemEngine {
    private static let resourceKeys: Set<URLResourceKey> = [
        .nameKey,
        .isDirectoryKey,
        .isPackageKey,
        .isHiddenKey,
        .isRegularFileKey,
        .isSymbolicLinkKey,
        .fileSizeKey,
        .contentModificationDateKey,
    ]
    /// Each of these costs far more per file than all of `resourceKeys`, so they are read only inside cloud folders.
    private static let cloudKeys: Set<URLResourceKey> = [
        .ubiquitousItemDownloadingStatusKey,
        .ubiquitousItemIsDownloadingKey,
    ]

    public init() {}

    public func contents(of directory: URL, includeHidden: Bool) throws -> [FileEntry] {
        guard directoryExists(at: directory) else {
            throw FileOperationError.directoryNotFound(directory.path)
        }
        let fm = FileManager.default
        let logicalDir = URL(fileURLWithPath: DirectoryHistory.normalize(directory.path))
        let resolvedDir = resolvedDirectoryURL(for: directory)
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        let keys = Self.isCloudDirectory(resolvedDir) ? Self.resourceKeys.union(Self.cloudKeys) : Self.resourceKeys
        let urls = try fm.contentsOfDirectory(at: resolvedDir, includingPropertiesForKeys: Array(keys), options: options)
        var kindsByExtension: [String: String] = [:]
        return urls.map { url in
            makeEntry(
                for: url,
                logicalURL: logicalDir.appendingPathComponent(url.lastPathComponent),
                keys: keys,
                kindsByExtension: &kindsByExtension
            )
        }
    }

    public func directoryExists(at url: URL) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return exists && isDir.boolValue
    }

    public func itemExists(at url: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { return true }
        return (try? fm.attributesOfItem(atPath: url.path)) != nil
    }

    public func childDirectories(of directory: URL, includeHidden: Bool) throws -> [URL] {
        guard directoryExists(at: directory) else {
            throw FileOperationError.directoryNotFound(directory.path)
        }
        let fm = FileManager.default
        let logicalDir = URL(fileURLWithPath: DirectoryHistory.normalize(directory.path))
        let resolvedDir = resolvedDirectoryURL(for: directory)
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]
        let urls = try fm.contentsOfDirectory(
            at: resolvedDir,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: options
        )
        return urls.compactMap { url in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            guard (values?.isDirectory ?? false) && !(values?.isPackage ?? false) else { return nil }
            return logicalDir.appendingPathComponent(url.lastPathComponent)
        }
    }

    public func createFolder(named name: String, in directory: URL) throws -> URL {
        let validName = try FileOperations.validateFileName(name)
        guard directoryExists(at: directory) else {
            throw FileOperationError.directoryNotFound(directory.path)
        }
        let target = directory.appendingPathComponent(validName, isDirectory: true)
        if itemExists(at: target) {
            throw FileOperationError.alreadyExists(validName)
        }
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        return target
    }

    public func renameItem(at url: URL, to newName: String) throws -> URL {
        let validName = try FileOperations.validateFileName(newName)
        guard itemExists(at: url) else {
            throw FileOperationError.sourceNotFound(url.path)
        }
        let parent = url.deletingLastPathComponent()
        let target = parent.appendingPathComponent(validName)
        if target.standardizedFileURL.path != url.standardizedFileURL.path
            && itemExists(at: target)
            && !CaseOnlyRename.matches(url, target) {
            throw FileOperationError.alreadyExists(validName)
        }
        try CaseOnlyRename.moveItem(at: url, to: target)
        return target
    }

    public func trashItem(at url: URL) throws -> URL? {
        guard itemExists(at: url) else {
            throw FileOperationError.sourceNotFound(url.path)
        }
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
        return resultingURL as URL?
    }

    public func copyItem(at source: URL, toDirectory destination: URL) throws -> URL {
        guard itemExists(at: source) else {
            throw FileOperationError.sourceNotFound(source.path)
        }
        guard directoryExists(at: destination) else {
            throw FileOperationError.directoryNotFound(destination.path)
        }
        if FileOperations.isDescendant(destination, of: source) {
            throw FileOperationError.cannotMoveIntoSelf(source.path)
        }
        let target = FileOperations.uniqueDestinationURL(
            for: source.lastPathComponent,
            in: destination,
            exists: itemExists(at:)
        )
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }

    public func moveItem(at source: URL, toDirectory destination: URL) throws -> URL {
        guard itemExists(at: source) else {
            throw FileOperationError.sourceNotFound(source.path)
        }
        guard directoryExists(at: destination) else {
            throw FileOperationError.directoryNotFound(destination.path)
        }
        if FileOperations.isDescendant(destination, of: source) {
            throw FileOperationError.cannotMoveIntoSelf(source.path)
        }
        let sameParent = DirectoryHistory.normalize(source.deletingLastPathComponent().path)
            == DirectoryHistory.normalize(destination.path)
        if sameParent {
            return source
        }
        let target = FileOperations.uniqueDestinationURL(
            for: source.lastPathComponent,
            in: destination,
            exists: itemExists(at:)
        )
        try FileManager.default.moveItem(at: source, to: target)
        return target
    }

    private func resolvedDirectoryURL(for directory: URL) -> URL {
        directory.resolvingSymlinksInPath()
    }

    /// Asked once per folder, because `.isUbiquitousItemKey` is also slow when read for every file.
    private static func isCloudDirectory(_ directory: URL) -> Bool {
        let path = directory.path + "/"
        if path.contains("/Library/CloudStorage/") || path.contains("/Library/Mobile Documents/") { return true }
        return (try? directory.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem ?? false
    }

    private func kindDescription(for url: URL, isPlainFolder: Bool) -> String {
        let values = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey])
        if let localized = values?.localizedTypeDescription, !localized.isEmpty { return localized }
        if isPlainFolder { return "Folder" }
        let ext = url.pathExtension.uppercased()
        return ext.isEmpty ? "Document" : "\(ext) File"
    }

    private func makeEntry(
        for resourceURL: URL,
        logicalURL: URL,
        keys: Set<URLResourceKey>,
        kindsByExtension: inout [String: String]
    ) -> FileEntry {
        let values = try? resourceURL.resourceValues(forKeys: keys)
        let name = values?.name ?? resourceURL.lastPathComponent
        let isSymlink = values?.isSymbolicLink ?? false
        var isDirectory = values?.isDirectory ?? false
        let isPackage = values?.isPackage ?? false
        if isSymlink && !isDirectory {
            var targetIsDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: resourceURL.path, isDirectory: &targetIsDir) {
                isDirectory = targetIsDir.boolValue
            }
        }
        let isHidden = (values?.isHidden ?? false) || name.hasPrefix(".")
        let size: Int64? = (isDirectory && !isPackage) ? nil : values?.fileSize.map(Int64.init)
        let kind: String
        let ext = resourceURL.pathExtension.lowercased()
        if (values?.isRegularFile ?? false) && !isPackage && !isSymlink && !ext.isEmpty {
            if let cached = kindsByExtension[ext] {
                kind = cached
            } else {
                kind = kindDescription(for: resourceURL, isPlainFolder: false)
                kindsByExtension[ext] = kind
            }
        } else {
            kind = kindDescription(for: resourceURL, isPlainFolder: isDirectory && !isPackage)
        }
        let cloudStatus: CloudItemStatus
        if isDirectory && !isPackage {
            cloudStatus = .local
        } else {
            cloudStatus = CloudItemStatus.detect(
                downloadingStatus: values?.ubiquitousItemDownloadingStatus,
                isDownloading: values?.ubiquitousItemIsDownloading ?? false,
                isDataless: CloudItemStatus.isDataless(path: resourceURL.path)
            )
        }
        return FileEntry(
            url: logicalURL,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isHidden: isHidden,
            isSymlink: isSymlink,
            size: size,
            modifiedAt: values?.contentModificationDate,
            kind: kind,
            cloudStatus: cloudStatus
        )
    }
}
