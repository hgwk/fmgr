import Darwin
import Foundation

public enum ConflictResolution: Equatable, Sendable {
    case keepBoth
    case replace
    /// Combines folders, and replaces files like `replace`.
    case merge
    case skip
}

public struct TransferConflict: Equatable, Sendable {
    public let source: URL
    /// The destination item with the same name, or nil when only another incoming item shares the name.
    public let existing: URL?

    public init(source: URL, existing: URL?) {
        self.source = source
        self.existing = existing
    }
}

public struct TransferConflictPlan: Equatable, Sendable {
    public let conflicts: [TransferConflict]
    /// True when either side of any conflict is a folder. Folders cannot be replaced.
    public let containsDirectoryConflict: Bool
    /// True when folders conflict and each of them meets another folder it can be merged into.
    public let canMerge: Bool

    public init(conflicts: [TransferConflict], containsDirectoryConflict: Bool, canMerge: Bool = false) {
        self.conflicts = conflicts
        self.containsDirectoryConflict = containsDirectoryConflict
        self.canMerge = canMerge
    }

    public var hasConflicts: Bool { !conflicts.isEmpty }
    public var existingCount: Int { conflicts.filter { $0.existing != nil }.count }
}

/// Finds name collisions before a cross-folder copy or move starts.
public enum TransferConflictPlanner {
    /// Reads the destination folder from disk, following its volume's case sensitivity.
    public static func plan(incoming: [URL], destination: URL) -> TransferConflictPlan {
        let folder = destination.resolvingSymlinksInPath()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let values = try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        return plan(
            incoming: incoming,
            destination: destination,
            existingNames: names,
            isCaseSensitive: values?.volumeSupportsCaseSensitiveNames ?? false,
            isDirectory: LocalFileSystemEngine().directoryExists(at:),
            isMergeable: FolderMerger.canMerge(_:into:)
        )
    }

    public static func plan(
        incoming: [URL],
        destination: URL,
        existingNames: [String],
        isCaseSensitive: Bool = false,
        isDirectory: (URL) -> Bool,
        isMergeable: (_ source: URL, _ existing: URL) -> Bool = { _, _ in false }
    ) -> TransferConflictPlan {
        var existingByKey: [String: String] = [:]
        for name in existingNames { existingByKey[nameKey(name, isCaseSensitive: isCaseSensitive)] = name }

        var incomingKeys = Set<String>()
        var conflicts: [TransferConflict] = []
        var containsDirectoryConflict = false
        var mergeChecks: [Bool] = []
        for source in incoming where !isInFolder(source, folder: destination) {
            let key = nameKey(source.lastPathComponent, isCaseSensitive: isCaseSensitive)
            let isDuplicateIncoming = !incomingKeys.insert(key).inserted
            let existing = existingByKey[key].map { destination.appendingPathComponent($0) }
            guard existing != nil || isDuplicateIncoming else { continue }
            conflicts.append(TransferConflict(source: source, existing: existing))
            if isDirectory(source) || existing.map(isDirectory) == true {
                containsDirectoryConflict = true
                // Without an existing item only another incoming one shares the name, and both are kept.
                if let existing { mergeChecks.append(isMergeable(source, existing)) }
            }
        }
        return TransferConflictPlan(
            conflicts: conflicts,
            containsDirectoryConflict: containsDirectoryConflict,
            canMerge: !mergeChecks.isEmpty && mergeChecks.allSatisfy { $0 }
        )
    }

    /// Unicode-normalized comparison key, so NFC and NFD spellings of a name match.
    static func nameKey(_ name: String, isCaseSensitive: Bool = false) -> String {
        let composed = name.precomposedStringWithCanonicalMapping
        return isCaseSensitive ? composed : composed.lowercased()
    }

    /// Compares folder identity when both exist, so an aliased path to the same folder is not treated as another folder.
    static func isInFolder(_ item: URL, folder: URL) -> Bool {
        let parent = item.deletingLastPathComponent()
        if DirectoryHistory.normalize(parent.path) == DirectoryHistory.normalize(folder.path) { return true }
        var parentInfo = stat()
        var folderInfo = stat()
        guard stat(parent.path, &parentInfo) == 0, stat(folder.path, &folderInfo) == 0 else { return false }
        return parentInfo.st_dev == folderInfo.st_dev && parentInfo.st_ino == folderInfo.st_ino
    }
}
