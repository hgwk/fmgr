import Foundation

public struct TransferFailure: Equatable, Sendable {
    public let url: URL
    public let message: String

    public init(url: URL, message: String) {
        self.url = url
        self.message = message
    }
}

/// Everything a batch finished, including work completed before a failure or cancellation.
public struct TransferOutcome: Equatable, Sendable {
    /// New locations for copy and move; original locations of trashed items for trash.
    public let urls: [URL]
    /// Undo records for move and trash; empty for copy.
    public let moveRecords: [FileMoveRecord]
    public let failures: [TransferFailure]
    public let wasCancelled: Bool
    /// Conflicting sources left alone by `.skip`.
    public let skipped: [URL]
    /// Every placed item when the batch replaced a file, for one-step undo; otherwise empty.
    public let replacePlacements: [TransferPlacement]

    public init(
        urls: [URL],
        moveRecords: [FileMoveRecord],
        failures: [TransferFailure],
        wasCancelled: Bool,
        skipped: [URL] = [],
        replacePlacements: [TransferPlacement] = []
    ) {
        self.urls = urls
        self.moveRecords = moveRecords
        self.failures = failures
        self.wasCancelled = wasCancelled
        self.skipped = skipped
        self.replacePlacements = replacePlacements
    }
}

/// Runs batch file operations one item at a time, continuing past items that fail.
public enum FileTransferRunner {
    /// Called before each item with the number of items already processed.
    public typealias Progress = @Sendable (_ completed: Int, _ total: Int, _ currentName: String) -> Void

    public static func copyItems(
        _ sources: [URL],
        toDirectory destination: URL,
        resolution: ConflictResolution = .keepBoth,
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        staging: any ReplaceStaging = LocalReplaceStaging(),
        isCancelled: @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        let replacer = FileReplacer(engine: engine, staging: staging, isMove: false)
        return transfer(sources, to: destination, resolution: resolution, replacer: replacer, isCancelled: isCancelled, progress: progress) { source in
            TransferPlacement(placed: try engine.copyItem(at: source, toDirectory: destination))
        }
    }

    public static func moveItems(
        _ sources: [URL],
        toDirectory destination: URL,
        resolution: ConflictResolution = .keepBoth,
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        staging: any ReplaceStaging = LocalReplaceStaging(),
        isCancelled: @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        let replacer = FileReplacer(engine: engine, staging: staging, isMove: true)
        return transfer(sources, to: destination, resolution: resolution, replacer: replacer, isCancelled: isCancelled, progress: progress) { source in
            TransferPlacement(placed: try engine.moveItem(at: source, toDirectory: destination), movedFrom: source)
        }
    }

    public static func trashItems(
        _ sources: [URL],
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        isCancelled: @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        run(sources, isCancelled: isCancelled, progress: progress) { source in
            let trashed = try engine.trashItem(at: source)
            return ItemResult(url: source, record: trashed.map { FileMoveRecord(from: source, to: $0) })
        }
    }

    private struct ItemResult {
        let url: URL
        var record: FileMoveRecord?
        var placement: TransferPlacement?
    }

    private static func transfer(
        _ sources: [URL],
        to destination: URL,
        resolution: ConflictResolution,
        replacer: FileReplacer,
        isCancelled: @Sendable () -> Bool,
        progress: Progress?,
        keepingBoth: (URL) throws -> TransferPlacement
    ) -> TransferOutcome {
        var placedKeys = Set<String>()
        return run(sources, isCancelled: isCancelled, progress: progress) { source in
            let target = destination.appendingPathComponent(source.lastPathComponent)
            let hasConflict = resolution != .keepBoth
                && !TransferConflictPlanner.isInFolder(source, folder: destination)
                && replacer.engine.itemExists(at: target)
            if hasConflict && resolution == .skip { return nil }

            // An item this batch just placed is never replaced, so same-named incoming files are all kept.
            let isPlacedByBatch = placedKeys.contains(TransferConflictPlanner.nameKey(target.lastPathComponent))
            let placement = hasConflict && !isPlacedByBatch
                ? try replacer.replace(target, with: source)
                : try keepingBoth(source)
            placedKeys.insert(TransferConflictPlanner.nameKey(placement.placed.lastPathComponent))

            guard let origin = placement.movedFrom else {
                return ItemResult(url: placement.placed, placement: placement)
            }
            // Moving into the same folder is a no-op with nothing to undo.
            guard DirectoryHistory.normalize(origin.path) != DirectoryHistory.normalize(placement.placed.path) else {
                return ItemResult(url: placement.placed)
            }
            return ItemResult(
                url: placement.placed,
                record: FileMoveRecord(from: origin, to: placement.placed),
                placement: placement
            )
        }
    }

    /// `operation` returns nil for a skipped item.
    private static func run(
        _ sources: [URL],
        isCancelled: @Sendable () -> Bool,
        progress: Progress?,
        operation: (URL) throws -> ItemResult?
    ) -> TransferOutcome {
        var results: [ItemResult] = []
        var skipped: [URL] = []
        var failures: [TransferFailure] = []
        var wasCancelled = false
        for (index, source) in sources.enumerated() {
            if isCancelled() {
                wasCancelled = true
                break
            }
            progress?(index, sources.count, source.lastPathComponent)
            do {
                if let result = try operation(source) {
                    results.append(result)
                } else {
                    skipped.append(source)
                }
            } catch {
                failures.append(TransferFailure(url: source, message: error.localizedDescription))
            }
        }
        let placements = results.compactMap(\.placement)
        return TransferOutcome(
            urls: results.map(\.url),
            moveRecords: results.compactMap(\.record),
            failures: failures,
            wasCancelled: wasCancelled,
            skipped: skipped,
            replacePlacements: placements.contains { $0.replaced != nil } ? placements : []
        )
    }
}

public enum FileReplaceError: Error, LocalizedError, Equatable, Sendable {
    case folderConflict(String)
    case trashFailed(name: String, reason: String)
    case placementFailed(name: String, reason: String)
    case needsManualRecovery(incomingPath: String, originalPath: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case let .folderConflict(name):
            return "\"\(name)\" was not replaced because folders cannot be replaced."
        case let .trashFailed(name, reason):
            return "\"\(name)\" was not replaced because the existing file could not be moved to the Trash: \(reason)"
        case let .placementFailed(name, reason):
            return "\"\(name)\" was not replaced: \(reason)"
        case let .needsManualRecovery(incomingPath, originalPath, reason):
            return "Replace stopped partway: \(reason)\nIncoming file: \(incomingPath)\nExisting file: \(originalPath)"
        }
    }
}

/// Exact-path file steps that `FileSystemEngine` does not offer.
public protocol ReplaceStaging: Sendable {
    func copyExact(from source: URL, to destination: URL) throws
    func moveExact(from source: URL, to destination: URL) throws
    /// Permanently deletes a staged temporary copy. Never called with a user's own file.
    func removeStagedCopy(at url: URL) throws
}

public struct LocalReplaceStaging: ReplaceStaging {
    public init() {}

    public func copyExact(from source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    public func moveExact(from source: URL, to destination: URL) throws {
        try CaseOnlyRename.moveItem(at: source, to: destination)
    }

    public func removeStagedCopy(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

/// Replaces one file by staging the incoming file first and moving the existing file to the Trash second.
struct FileReplacer {
    let engine: any FileSystemEngine
    let staging: any ReplaceStaging
    let isMove: Bool

    func replace(_ target: URL, with source: URL) throws -> TransferPlacement {
        let name = target.lastPathComponent
        guard !engine.directoryExists(at: target), !engine.directoryExists(at: source) else {
            throw FileReplaceError.folderConflict(name)
        }
        // On a case-insensitive volume the existing file may be spelled differently; undo must restore that spelling.
        let diskName = (try? target.resourceValues(forKeys: [.nameKey]))?.name ?? name
        let existing = target.deletingLastPathComponent().appendingPathComponent(diskName)
        let staged = target.deletingLastPathComponent().appendingPathComponent(".fmgr-replace-\(UUID().uuidString)")

        do {
            if isMove {
                try staging.moveExact(from: source, to: staged)
            } else {
                try staging.copyExact(from: source, to: staged)
            }
        } catch {
            guard engine.itemExists(at: staged) else { throw error }
            // Without its source, the staged file is the only copy left, so report it instead of deleting it.
            guard !isMove || engine.itemExists(at: source) else {
                throw recoveryError(incoming: staged, original: existing, reason: error)
            }
            try? staging.removeStagedCopy(at: staged)
            throw error
        }

        let trashed: URL?
        do {
            trashed = try engine.trashItem(at: existing)
        } catch {
            try unstage(staged, source: source, existing: existing, reason: error)
            throw FileReplaceError.trashFailed(name: name, reason: error.localizedDescription)
        }

        do {
            try staging.moveExact(from: staged, to: target)
        } catch {
            if let trashed {
                do {
                    try staging.moveExact(from: trashed, to: existing)
                } catch {
                    throw recoveryError(incoming: staged, original: trashed, reason: error)
                }
            }
            try unstage(staged, source: source, existing: existing, reason: error)
            throw FileReplaceError.placementFailed(name: name, reason: error.localizedDescription)
        }
        return TransferPlacement(
            placed: target,
            movedFrom: isMove ? source : nil,
            replaced: trashed.map { FileMoveRecord(from: existing, to: $0) }
        )
    }

    /// Returns a moved file to its source, or deletes the temporary copy.
    private func unstage(_ staged: URL, source: URL, existing: URL, reason: any Error) throws {
        guard isMove else {
            try? staging.removeStagedCopy(at: staged)
            return
        }
        do {
            try staging.moveExact(from: staged, to: source)
        } catch {
            throw recoveryError(incoming: staged, original: existing, reason: reason)
        }
    }

    private func recoveryError(incoming: URL, original: URL, reason: any Error) -> FileReplaceError {
        .needsManualRecovery(
            incomingPath: incoming.path,
            originalPath: original.path,
            reason: reason.localizedDescription
        )
    }
}
