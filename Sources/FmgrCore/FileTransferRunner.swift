import Foundation
import os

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
        run(sources, isCancelled: isCancelled, progress: progress) { source, _, _ in
            let trashed = try engine.trashItem(at: source)
            return ItemResult(url: source, record: trashed.map { FileMoveRecord(from: source, to: $0) })
        }
    }

    private struct ItemResult {
        /// Nil when a merge finished only part of the folder.
        let url: URL?
        var record: FileMoveRecord?
        var placements: [TransferPlacement] = []
        var merge: FolderMerger.Result?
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
        return run(sources, isCancelled: isCancelled, progress: progress) { source, control, reportMerge in
            let target = destination.appendingPathComponent(source.lastPathComponent)
            let hasConflict = resolution != .keepBoth
                && !TransferConflictPlanner.isInFolder(source, folder: destination)
                && replacer.engine.itemExists(at: target)
            if hasConflict && resolution == .skip { return nil }

            // An item this batch just placed is never replaced, so same-named incoming files are all kept.
            let isPlacedByBatch = placedKeys.contains(TransferConflictPlanner.nameKey(target.lastPathComponent))
            if hasConflict, !isPlacedByBatch, resolution == .merge,
               TransferItemKind(of: source) == .folder, TransferItemKind(of: target) == .folder {
                let merger = FolderMerger(replacer: replacer, control: control, onItem: reportMerge)
                let merge = try merger.merge(source, into: target)
                placedKeys.insert(TransferConflictPlanner.nameKey(target.lastPathComponent))
                return ItemResult(url: merge.isComplete ? target : nil, placements: merge.placements, merge: merge)
            }
            let placement = hasConflict && !isPlacedByBatch
                ? try replacer.replace(target, with: source, control: control)
                : try keepingBoth(source, control)
            placedKeys.insert(TransferConflictPlanner.nameKey(placement.placed.lastPathComponent))

            guard let origin = placement.movedFrom else {
                return ItemResult(url: placement.placed, placements: [placement])
            }
            // Moving into the same folder is a no-op with nothing to undo.
            guard DirectoryHistory.normalize(origin.path) != DirectoryHistory.normalize(placement.placed.path) else {
                return ItemResult(url: placement.placed)
            }
            return ItemResult(
                url: placement.placed,
                record: FileMoveRecord(from: origin, to: placement.placed),
                placements: [placement]
            )
        }
    }

    /// `operation` returns nil for a skipped item.
    private static func run(
        _ sources: [URL],
        isCancelled: @escaping @Sendable () -> Bool,
        progress: Progress?,
        operation: (URL, TransferControl, @escaping (String) -> Void) throws -> ItemResult?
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
            let total = sources.count
            let current = OSAllocatedUnfairLock(initialState: (name: source.lastPathComponent, isMerging: false))
            let report: @Sendable (Int64?, Int64?) -> Void = { copied, all in
                let (name, isMerging) = current.withLock { $0 }
                progress?(TransferProgress(
                    completed: index, total: total, currentName: name, copiedBytes: copied, totalBytes: all, isMerging: isMerging
                ))
            }
            report(nil, nil)
            let control = TransferControl(isCancelled: isCancelled) { report($0, $1) }
            do {
                let result = try operation(source, control) { name in
                    current.withLock { $0 = (name, true) }
                    report(nil, nil)
                }
                if let result {
                    results.append(result)
                    failures += result.merge?.failures ?? []
                    if result.merge?.wasCancelled == true {
                        wasCancelled = true
                        break items
                    }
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
        let placements = results.flatMap(\.placements)
        let hasMergedFolders = results.contains { $0.merge != nil }
        return TransferOutcome(
            urls: results.compactMap(\.url),
            moveRecords: results.compactMap(\.record),
            failures: failures,
            wasCancelled: wasCancelled,
            skipped: skipped,
            replacePlacements: hasMergedFolders || placements.contains { $0.replaced != nil } ? placements : [],
            hasMergedFolders: hasMergedFolders
        )
    }
}
