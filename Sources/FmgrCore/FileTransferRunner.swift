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

public struct TransferProgress: Equatable, Sendable {
    /// Items already processed, not counting the current one.
    public let completed: Int
    public let total: Int
    public let currentName: String
    /// Bytes of the current item; nil unless it is being copied byte by byte to another volume.
    public let copiedBytes: Int64?
    public let totalBytes: Int64?

    public init(completed: Int, total: Int, currentName: String, copiedBytes: Int64? = nil, totalBytes: Int64? = nil) {
        self.completed = completed
        self.total = total
        self.currentName = currentName
        self.copiedBytes = copiedBytes
        self.totalBytes = totalBytes
    }

    /// For example `Copying 2 of 5…` or `Copying 2 of 5 — 148 MB / 512 MB…`.
    public func statusText(verb: String) -> String {
        let position = "\(verb) \(completed + 1) of \(total)"
        guard let copiedBytes, let totalBytes, totalBytes > 0 else { return "\(position)…" }
        let copied = ByteCountFormatter.string(fromByteCount: copiedBytes, countStyle: .file)
        let all = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        return "\(position) — \(copied) / \(all)…"
    }
}

/// Runs batch file operations one item at a time, continuing past items that fail.
public enum FileTransferRunner {
    /// Called before each item, and repeatedly during an item that is copied byte by byte.
    public typealias Progress = @Sendable (TransferProgress) -> Void

    public static func copyItems(
        _ sources: [URL],
        toDirectory destination: URL,
        resolution: ConflictResolution = .keepBoth,
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        staging: any ReplaceStaging = LocalReplaceStaging(),
        isCancelled: @escaping @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        let replacer = FileReplacer(engine: engine, staging: staging, isMove: false)
        return transfer(sources, to: destination, resolution: resolution, replacer: replacer, isCancelled: isCancelled, progress: progress) { source, control in
            TransferPlacement(placed: try engine.copyItem(at: source, toDirectory: destination, control: control))
        }
    }

    public static func moveItems(
        _ sources: [URL],
        toDirectory destination: URL,
        resolution: ConflictResolution = .keepBoth,
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        staging: any ReplaceStaging = LocalReplaceStaging(),
        isCancelled: @escaping @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        let replacer = FileReplacer(engine: engine, staging: staging, isMove: true)
        return transfer(sources, to: destination, resolution: resolution, replacer: replacer, isCancelled: isCancelled, progress: progress) { source, control in
            TransferPlacement(placed: try engine.moveItem(at: source, toDirectory: destination, control: control), movedFrom: source)
        }
    }

    public static func trashItems(
        _ sources: [URL],
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        isCancelled: @escaping @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        run(sources, isCancelled: isCancelled, progress: progress) { source, _ in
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
        isCancelled: @escaping @Sendable () -> Bool,
        progress: Progress?,
        keepingBoth: (URL, TransferControl) throws -> TransferPlacement
    ) -> TransferOutcome {
        var placedKeys = Set<String>()
        return run(sources, isCancelled: isCancelled, progress: progress) { source, control in
            let target = destination.appendingPathComponent(source.lastPathComponent)
            let hasConflict = resolution != .keepBoth
                && !TransferConflictPlanner.isInFolder(source, folder: destination)
                && replacer.engine.itemExists(at: target)
            if hasConflict && resolution == .skip { return nil }

            // An item this batch just placed is never replaced, so same-named incoming files are all kept.
            let isPlacedByBatch = placedKeys.contains(TransferConflictPlanner.nameKey(target.lastPathComponent))
            let placement = hasConflict && !isPlacedByBatch
                ? try replacer.replace(target, with: source, control: control)
                : try keepingBoth(source, control)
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
        isCancelled: @escaping @Sendable () -> Bool,
        progress: Progress?,
        operation: (URL, TransferControl) throws -> ItemResult?
    ) -> TransferOutcome {
        var results: [ItemResult] = []
        var skipped: [URL] = []
        var failures: [TransferFailure] = []
        var wasCancelled = false
        items: for (index, source) in sources.enumerated() {
            if isCancelled() {
                wasCancelled = true
                break
            }
            let (total, name) = (sources.count, source.lastPathComponent)
            progress?(TransferProgress(completed: index, total: total, currentName: name))
            let control = TransferControl(isCancelled: isCancelled) { copied, all in
                progress?(TransferProgress(completed: index, total: total, currentName: name, copiedBytes: copied, totalBytes: all))
            }
            do {
                if let result = try operation(source, control) {
                    results.append(result)
                } else {
                    skipped.append(source)
                }
            } catch CopyFileError.cancelled {
                wasCancelled = true
                break items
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
