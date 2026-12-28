import Foundation

public struct PersistedTrashRecord: Codable, Equatable, Sendable {
    public let fromPath: String
    public let toPath: String

    public init(fromPath: String, toPath: String) {
        self.fromPath = fromPath
        self.toPath = toPath
    }
}

public struct PersistedTrashUndoSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var actions: [[PersistedTrashRecord]]

    public init(version: Int = PersistedTrashUndoSnapshot.currentVersion, actions: [[PersistedTrashRecord]]) {
        self.version = version
        self.actions = actions
    }
}

/// Persists recent Trash-restorable undo entries alongside `session.json` so `⌘Z` survives restarts.
public struct FileUndoHistoryStore: Sendable {
    public static let defaultMaxActions = 30
    public static let fileName = "trash-undo-history.json"

    public let fileURL: URL
    public let maxActions: Int

    public init(
        fileURL: URL = FileUndoHistoryStore.defaultFileURL(),
        maxActions: Int = FileUndoHistoryStore.defaultMaxActions
    ) {
        self.fileURL = fileURL
        self.maxActions = max(1, maxActions)
    }

    public static func fileURL(alongside sessionURL: URL) -> URL {
        sessionURL.deletingLastPathComponent().appendingPathComponent(fileName)
    }

    public static func defaultFileURL() -> URL {
        fileURL(alongside: SessionStore.defaultFileURL())
    }

    public func load(
        itemExists: (URL) -> Bool = { LocalFileSystemEngine().itemExists(at: $0) }
    ) -> [FileUndoAction] {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(PersistedTrashUndoSnapshot.self, from: data),
              snapshot.version == PersistedTrashUndoSnapshot.currentVersion else {
            return []
        }

        var restored: [FileUndoAction] = []
        for rawItems in snapshot.actions.suffix(maxActions) {
            guard !rawItems.isEmpty else { continue }
            let records = rawItems.map {
                FileMoveRecord(
                    from: URL(fileURLWithPath: $0.fromPath),
                    to: URL(fileURLWithPath: $0.toPath)
                )
            }
            // Drop any batch missing even one trashed item so partial restores never surprise users.
            if records.allSatisfy({ itemExists($0.to) }) {
                restored.append(.trash(items: records))
            }
        }
        return restored
    }

    public func save(from undoStack: FileUndoStack) throws {
        let trashActions: [[PersistedTrashRecord]] = undoStack.undoStack.compactMap { action in
            guard case let .trash(items) = action, !items.isEmpty else { return nil }
            return items.map { PersistedTrashRecord(fromPath: $0.from.path, toPath: $0.to.path) }
        }
        let capped = Array(trashActions.suffix(maxActions))
        if capped.isEmpty && !FileManager.default.fileExists(atPath: fileURL.path) {
            return
        }
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(PersistedTrashUndoSnapshot(actions: capped))
        try data.write(to: fileURL, options: .atomic)
    }
}
