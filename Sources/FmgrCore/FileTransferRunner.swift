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

    public init(urls: [URL], moveRecords: [FileMoveRecord], failures: [TransferFailure], wasCancelled: Bool) {
        self.urls = urls
        self.moveRecords = moveRecords
        self.failures = failures
        self.wasCancelled = wasCancelled
    }
}

/// Runs batch file operations one item at a time, continuing past items that fail.
public enum FileTransferRunner {
    /// Called before each item with the number of items already processed.
    public typealias Progress = @Sendable (_ completed: Int, _ total: Int, _ currentName: String) -> Void

    public static func copyItems(
        _ sources: [URL],
        toDirectory destination: URL,
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        isCancelled: @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        run(sources, isCancelled: isCancelled, progress: progress) { source in
            (try engine.copyItem(at: source, toDirectory: destination), nil)
        }
    }

    public static func moveItems(
        _ sources: [URL],
        toDirectory destination: URL,
        using engine: any FileSystemEngine = LocalFileSystemEngine(),
        isCancelled: @Sendable () -> Bool = { false },
        progress: Progress? = nil
    ) -> TransferOutcome {
        run(sources, isCancelled: isCancelled, progress: progress) { source in
            let moved = try engine.moveItem(at: source, toDirectory: destination)
            let isSameLocation = DirectoryHistory.normalize(source.path) == DirectoryHistory.normalize(moved.path)
            return (moved, isSameLocation ? nil : FileMoveRecord(from: source, to: moved))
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
            return (source, trashed.map { FileMoveRecord(from: source, to: $0) })
        }
    }

    private static func run(
        _ sources: [URL],
        isCancelled: @Sendable () -> Bool,
        progress: Progress?,
        operation: (URL) throws -> (url: URL, record: FileMoveRecord?)
    ) -> TransferOutcome {
        var urls: [URL] = []
        var records: [FileMoveRecord] = []
        var failures: [TransferFailure] = []
        var wasCancelled = false
        for (index, source) in sources.enumerated() {
            if isCancelled() {
                wasCancelled = true
                break
            }
            progress?(index, sources.count, source.lastPathComponent)
            do {
                let result = try operation(source)
                urls.append(result.url)
                if let record = result.record { records.append(record) }
            } catch {
                failures.append(TransferFailure(url: source, message: error.localizedDescription))
            }
        }
        return TransferOutcome(urls: urls, moveRecords: records, failures: failures, wasCancelled: wasCancelled)
    }
}
