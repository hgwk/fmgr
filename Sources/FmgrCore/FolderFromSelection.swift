import Darwin
import Foundation

/// Result of creating a folder and moving a selection into it.
public struct FolderFromSelection: Sendable {
    public let folder: URL
    public let outcome: TransferOutcome

    /// Oldest first: undoing moves the items back out before it removes the folder.
    public var undoActions: [FileUndoAction] {
        guard !outcome.moveRecords.isEmpty else { return [] }
        return [.create(kind: .createFolder, items: [folder]), .move(items: outcome.moveRecords)]
    }

    /// Throws without moving anything when the name is invalid or taken. Items that fail to move stay where they were,
    /// and the new folder is removed again when nothing could be moved.
    public static func create(
        named name: String,
        in parent: URL,
        moving sources: [URL],
        using engine: any FileSystemEngine = LocalFileSystemEngine()
    ) throws -> FolderFromSelection {
        let folder = try engine.createFolder(named: name, in: parent)
        let outcome = FileTransferRunner.moveItems(sources, toDirectory: folder, using: engine)
        // `rmdir` refuses to remove a folder that is not empty.
        if outcome.urls.isEmpty { rmdir(folder.path) }
        return FolderFromSelection(folder: folder, outcome: outcome)
    }
}
