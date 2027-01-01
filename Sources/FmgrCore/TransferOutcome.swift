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
    /// Every placed item when the batch replaced a file or merged a folder, for one-step undo; otherwise empty.
    public let replacePlacements: [TransferPlacement]
    /// True when `urls` can hold a folder that existed before the batch, which undo must never trash.
    public let hasMergedFolders: Bool

    public init(
        urls: [URL],
        moveRecords: [FileMoveRecord],
        failures: [TransferFailure],
        wasCancelled: Bool,
        skipped: [URL] = [],
        replacePlacements: [TransferPlacement] = [],
        hasMergedFolders: Bool = false
    ) {
        self.urls = urls
        self.moveRecords = moveRecords
        self.failures = failures
        self.wasCancelled = wasCancelled
        self.skipped = skipped
        self.replacePlacements = replacePlacements
        self.hasMergedFolders = hasMergedFolders
    }

    public var copyUndoAction: FileUndoAction? {
        if let placementUndoAction { return placementUndoAction }
        return urls.isEmpty || hasMergedFolders ? nil : .create(kind: .copy, items: urls)
    }

    public var moveUndoAction: FileUndoAction? {
        if let placementUndoAction { return placementUndoAction }
        return moveRecords.isEmpty ? nil : .move(items: moveRecords)
    }

    private var placementUndoAction: FileUndoAction? {
        replacePlacements.isEmpty ? nil : .replace(items: replacePlacements)
    }
}
