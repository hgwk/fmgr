import Foundation

public struct SyncOperation: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case copyNew
        case updateExisting
    }

    public let sourceURL: URL
    public let destinationURL: URL
    public let archiveURL: URL?
    public let kind: Kind

    public init(sourceURL: URL, destinationURL: URL, archiveURL: URL? = nil, kind: Kind) {
        self.sourceURL = sourceURL
        self.destinationURL = destinationURL
        self.archiveURL = archiveURL
        self.kind = kind
    }
}

public struct SyncPlan: Equatable, Sendable {
    public let operations: [SyncOperation]
    public let skippedCloudOnly: [String]
    public let skippedDirectories: [String]

    public init(operations: [SyncOperation], skippedCloudOnly: [String] = [], skippedDirectories: [String] = []) {
        self.operations = operations
        self.skippedCloudOnly = skippedCloudOnly
        self.skippedDirectories = skippedDirectories
    }

    public var copyNewCount: Int { operations.filter { $0.kind == .copyNew }.count }
    public var updateCount: Int { operations.filter { $0.kind == .updateExisting }.count }
    public var isEmpty: Bool { operations.isEmpty }
}

/// Safe one-way dual-pane sync that archives overwritten files inside `Previous Versions/`.
public enum DirectorySync {
    public static let archiveFolderName = "Previous Versions"

    private static let stampFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        return fmt
    }()

    public static func archiveURL(
        for fileName: String,
        in archiveDir: URL,
        timestamp: String,
        exists: (URL) -> Bool
    ) -> URL {
        let (stem, ext) = splitName(fileName)
        let stamped = ext.isEmpty ? "\(stem)_\(timestamp)" : "\(stem)_\(timestamp).\(ext)"
        return FileOperations.uniqueDestinationURL(for: stamped, in: archiveDir, exists: exists)
    }

    public static func planSync(
        from sourceEntries: [FileEntry],
        sourceDir: URL,
        to destEntries: [FileEntry],
        destDir: URL,
        badges: [String: DiffBadge],
        now: Date = Date(),
        exists: ((URL) -> Bool)? = nil
    ) -> SyncPlan {
        let fileManager = FileManager.default
        let checkExists = exists ?? { fileManager.fileExists(atPath: $0.path) }
        let timestamp = stampFormatter.string(from: now)
        let archiveDir = destDir.appendingPathComponent(archiveFolderName, isDirectory: true)

        var destByKey: [String: FileEntry] = [:]
        for entry in destEntries {
            destByKey[DirectoryDiff.canonicalKey(entry.name)] = entry
        }

        var operations: [SyncOperation] = []
        var skippedCloudOnly: [String] = []
        var skippedDirectories: [String] = []
        var reservedArchives = Set<String>()

        for entry in sourceEntries {
            let key = DirectoryDiff.canonicalKey(entry.name)
            guard let badge = badges[key], badge == .onlyHere || badge == .newerHere else {
                continue
            }
            if entry.isTraversableDirectory {
                skippedDirectories.append(entry.name)
                continue
            }
            let resolvedSource = entry.url.resolvingSymlinksInPath()
            if entry.cloudStatus == .cloudOnly || CloudItemStatus.isDataless(path: resolvedSource.path) {
                skippedCloudOnly.append(entry.name)
                continue
            }

            if badge == .onlyHere {
                let target = destDir.appendingPathComponent(entry.name)
                operations.append(SyncOperation(sourceURL: entry.url, destinationURL: target, kind: .copyNew))
            } else {
                let target = destByKey[key]?.url ?? destDir.appendingPathComponent(entry.name)
                let archived = archiveURL(for: target.lastPathComponent, in: archiveDir, timestamp: timestamp) { candidate in
                    reservedArchives.contains(candidate.path) || checkExists(candidate)
                }
                reservedArchives.insert(archived.path)
                operations.append(SyncOperation(
                    sourceURL: entry.url,
                    destinationURL: target,
                    archiveURL: archived,
                    kind: .updateExisting
                ))
            }
        }

        return SyncPlan(
            operations: operations,
            skippedCloudOnly: skippedCloudOnly,
            skippedDirectories: skippedDirectories
        )
    }

    public static func execute(
        _ plan: SyncPlan,
        using fileManager: FileManager = .default
    ) throws -> (copied: Int, updated: Int, archived: Int) {
        var copied = 0
        var updated = 0
        var archived = 0

        for op in plan.operations {
            switch op.kind {
            case .copyNew:
                try fileManager.copyItem(at: op.sourceURL, to: op.destinationURL)
                copied += 1
            case .updateExisting:
                guard let archive = op.archiveURL else { continue }
                let archiveDir = archive.deletingLastPathComponent()
                if !fileManager.fileExists(atPath: archiveDir.path) {
                    try fileManager.createDirectory(at: archiveDir, withIntermediateDirectories: true)
                }
                try fileManager.moveItem(at: op.destinationURL, to: archive)
                do {
                    try fileManager.copyItem(at: op.sourceURL, to: op.destinationURL)
                } catch {
                    try? fileManager.moveItem(at: archive, to: op.destinationURL)
                    throw error
                }
                updated += 1
                archived += 1
            }
        }
        return (copied, updated, archived)
    }

    private static func splitName(_ name: String) -> (stem: String, ext: String) {
        if name.hasPrefix(".") && !name.dropFirst().contains(".") {
            return (name, "")
        }
        let ns = name as NSString
        let ext = ns.pathExtension
        return ext.isEmpty ? (name, "") : (ns.deletingPathExtension, ext)
    }
}
