import Foundation

public struct FileMoveRecord: Equatable, Sendable {
    public let from: URL
    public let to: URL

    public init(from: URL, to: URL) {
        self.from = from
        self.to = to
    }
}

public enum CreatedItemKind: String, Equatable, Sendable {
    case copy
    case createFolder
    case createZip
    case extract

    public var menuTitle: String {
        switch self {
        case .copy: return "Copy"
        case .createFolder: return "New Folder"
        case .createZip: return "Create Zip"
        case .extract: return "Extract"
        }
    }
}

public enum FileUndoAction: Equatable, Sendable {
    case rename(from: URL, to: URL)
    case move(items: [FileMoveRecord])
    case trash(items: [FileMoveRecord])
    case create(kind: CreatedItemKind, items: [URL], trashed: [FileMoveRecord] = [])
    /// A copy or move batch that replaced at least one existing file or merged a folder.
    case replace(items: [TransferPlacement])
    case setTags(changes: [FinderTagChange])

    public var menuTitle: String {
        switch self {
        case .rename: return "Rename"
        case .move: return "Move"
        case .trash: return "Move to Trash"
        case let .create(kind, _, _): return kind.menuTitle
        case let .replace(items): return items.contains { $0.role != .item } ? "Merge" : "Replace"
        case .setTags: return "Tags"
        }
    }
}

public enum FileUndoError: Error, LocalizedError, Equatable, Sendable {
    case sourceMissing(String)
    case destinationExists(String)
    case nothingToUndo
    case nothingToRedo

    public var errorDescription: String? {
        switch self {
        case let .sourceMissing(name): return "Item is missing: \(name)"
        case let .destinationExists(name): return "An item named \"\(name)\" already exists at destination."
        case .nothingToUndo: return "Nothing to undo."
        case .nothingToRedo: return "Nothing to redo."
        }
    }
}

public protocol FileUndoExecutor: Sendable {
    func itemExists(at url: URL) -> Bool
    func moveExact(from source: URL, to destination: URL) throws
    func trashItem(at url: URL) throws -> URL?
    func setTags(_ tags: [FinderTag], at url: URL) throws
}

public struct LocalFileUndoExecutor: FileUndoExecutor {
    public init() {}

    public func itemExists(at url: URL) -> Bool {
        LocalFileSystemEngine().itemExists(at: url)
    }

    public func moveExact(from source: URL, to destination: URL) throws {
        try CaseOnlyRename.moveItem(at: source, to: destination)
    }

    public func trashItem(at url: URL) throws -> URL? {
        try LocalFileSystemEngine().trashItem(at: url)
    }
}

/// Collision-safe undo/redo history for Rename, Move, Move to Trash, Copy, New Folder, Create Zip, Extract, Replace, and Tags.
public struct FileUndoStack: Equatable, Sendable {
    public static let defaultMaxDepth = 50

    public let maxDepth: Int
    public private(set) var undoStack: [FileUndoAction] = []
    public private(set) var redoStack: [FileUndoAction] = []

    public init(maxDepth: Int = FileUndoStack.defaultMaxDepth) {
        self.maxDepth = max(1, maxDepth)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoTitle: String? { undoStack.last?.menuTitle }
    public var redoTitle: String? { redoStack.last?.menuTitle }

    public mutating func push(_ action: FileUndoAction) {
        switch action {
        case let .move(items) where items.isEmpty,
             let .trash(items) where items.isEmpty:
            return
        case let .create(_, urls, _) where urls.isEmpty:
            return
        case let .replace(items) where items.isEmpty:
            return
        case let .setTags(changes) where changes.isEmpty:
            return
        default:
            break
        }
        redoStack.removeAll()
        undoStack.append(action)
        if undoStack.count > maxDepth {
            undoStack.removeFirst(undoStack.count - maxDepth)
        }
    }

    @discardableResult
    public mutating func undo(using ops: any FileUndoExecutor) throws -> FileUndoAction {
        guard let action = undoStack.popLast() else { throw FileUndoError.nothingToUndo }
        do {
            let updated: FileUndoAction
            if case let .create(kind, items, _) = action {
                let trashed = try trashWithRollback(items, using: ops)
                guard !trashed.isEmpty else { return action }
                updated = .create(kind: kind, items: trashed.reversed().map(\.from), trashed: trashed)
            } else if case let .replace(items) = action {
                updated = .replace(items: try FileUndoReplace.undo(items, using: ops))
            } else if case let .setTags(changes) = action {
                try FinderTagChange.applyAll(changes.map(\.reversed), using: ops)
                updated = action
            } else {
                let pairs = inverseMoves(for: action)
                try validateMoves(pairs, using: ops)
                try executeMoves(pairs, using: ops)
                updated = action
            }
            redoStack.append(updated)
            return updated
        } catch {
            undoStack.append(action)
            throw error
        }
    }

    @discardableResult
    public mutating func redo(using ops: any FileUndoExecutor) throws -> FileUndoAction {
        guard let action = redoStack.popLast() else { throw FileUndoError.nothingToRedo }
        do {
            let updated: FileUndoAction
            switch action {
            case let .rename(from, to):
                let pairs = [FileMoveRecord(from: from, to: to)]
                try validateMoves(pairs, using: ops)
                try executeMoves(pairs, using: ops)
                updated = action
            case let .move(items):
                try validateMoves(items, using: ops)
                try executeMoves(items, using: ops)
                updated = action
            case let .trash(items):
                for item in items where !ops.itemExists(at: item.from) {
                    throw FileUndoError.sourceMissing(item.from.lastPathComponent)
                }
                let newRecords = try trashWithRollback(items.map(\.from), using: ops)
                updated = .trash(items: newRecords.reversed())
            case let .create(kind, items, trashed):
                guard !trashed.isEmpty else { throw FileUndoError.nothingToRedo }
                let restorePairs = trashed.reversed().map { FileMoveRecord(from: $0.to, to: $0.from) }
                try validateMoves(restorePairs, using: ops)
                try executeMoves(restorePairs, using: ops)
                updated = .create(kind: kind, items: items, trashed: [])
            case let .replace(items):
                updated = .replace(items: try FileUndoReplace.redo(items, using: ops))
            case let .setTags(changes):
                try FinderTagChange.applyAll(changes, using: ops)
                updated = action
            }
            if case let .trash(newItems) = updated, newItems.isEmpty {
                return updated
            }
            undoStack.append(updated)
            return updated
        } catch {
            redoStack.append(action)
            throw error
        }
    }

    private func trashWithRollback(_ urls: [URL], using ops: any FileUndoExecutor) throws -> [FileMoveRecord] {
        for url in urls where !ops.itemExists(at: url) {
            throw FileUndoError.sourceMissing(url.lastPathComponent)
        }
        var trashed: [FileMoveRecord] = []
        do {
            for url in urls.reversed() {
                if let trashedURL = try ops.trashItem(at: url) {
                    trashed.append(FileMoveRecord(from: url, to: trashedURL))
                }
            }
            return trashed
        } catch {
            for rec in trashed.reversed() where !ops.itemExists(at: rec.from) {
                try? ops.moveExact(from: rec.to, to: rec.from)
            }
            throw error
        }
    }

    private func inverseMoves(for action: FileUndoAction) -> [FileMoveRecord] {
        switch action {
        case let .rename(from, to):
            return [FileMoveRecord(from: to, to: from)]
        case let .move(items), let .trash(items):
            return items.reversed().map { FileMoveRecord(from: $0.to, to: $0.from) }
        case .create, .replace, .setTags:
            return []
        }
    }

    private func validateMoves(_ moves: [FileMoveRecord], using ops: any FileUndoExecutor) throws {
        let vacating = Set(moves.map { DirectoryHistory.normalize($0.from.path) })
        for move in moves {
            guard ops.itemExists(at: move.from) else {
                throw FileUndoError.sourceMissing(move.from.lastPathComponent)
            }
            let destNorm = DirectoryHistory.normalize(move.to.path)
            let same = DirectoryHistory.normalize(move.from.path) == destNorm
            if !same && !vacating.contains(destNorm) && ops.itemExists(at: move.to)
                && !CaseOnlyRename.matches(move.from, move.to) {
                throw FileUndoError.destinationExists(move.to.lastPathComponent)
            }
        }
    }

    private func executeMoves(_ moves: [FileMoveRecord], using ops: any FileUndoExecutor) throws {
        let vacating = Set(moves.map { DirectoryHistory.normalize($0.from.path) })
        let hasOverlap = moves.contains { move in
            let dest = DirectoryHistory.normalize(move.to.path)
            return dest != DirectoryHistory.normalize(move.from.path) && vacating.contains(dest)
        }
        if hasOverlap {
            var staged: [(source: URL, temp: URL, dest: URL)] = []
            do {
                for move in moves {
                    let temp = move.from.deletingLastPathComponent()
                        .appendingPathComponent(".fmgr-undo-\(UUID().uuidString)")
                    try ops.moveExact(from: move.from, to: temp)
                    staged.append((move.from, temp, move.to))
                }
            } catch {
                for done in staged.reversed() { try? ops.moveExact(from: done.temp, to: done.source) }
                throw error
            }
            var finished = 0
            do {
                for item in staged {
                    try ops.moveExact(from: item.temp, to: item.dest)
                    finished += 1
                }
            } catch {
                for idx in stride(from: finished - 1, through: 0, by: -1) {
                    try? ops.moveExact(from: staged[idx].dest, to: staged[idx].temp)
                }
                for item in staged.reversed() { try? ops.moveExact(from: item.temp, to: item.source) }
                throw error
            }
            return
        }
        var completed: [FileMoveRecord] = []
        do {
            for move in moves {
                try ops.moveExact(from: move.from, to: move.to)
                completed.append(move)
            }
        } catch {
            // Best-effort rollback so disk state remains consistent when a batch fails midway.
            for done in completed.reversed() {
                try? ops.moveExact(from: done.to, to: done.from)
            }
            throw error
        }
    }
}
