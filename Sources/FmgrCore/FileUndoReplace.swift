import Foundation

/// One item placed by a copy or move batch that replaced at least one existing file.
public struct TransferPlacement: Equatable, Sendable {
    public let placed: URL
    /// Where a moved item came from; nil for a copy.
    public let movedFrom: URL?
    /// The replaced file's original location and its location in the Trash; nil when nothing was replaced.
    public let replaced: FileMoveRecord?
    /// Where undo put a copied item, so redo can bring it back.
    public let undoneCopy: URL?

    public init(placed: URL, movedFrom: URL? = nil, replaced: FileMoveRecord? = nil, undoneCopy: URL? = nil) {
        self.placed = placed
        self.movedFrom = movedFrom
        self.replaced = replaced
        self.undoneCopy = undoneCopy
    }
}

/// Undoes and redoes a replacing transfer as one step: either every item changes or none does.
enum FileUndoReplace {
    static func undo(_ items: [TransferPlacement], using ops: any FileUndoExecutor) throws -> [TransferPlacement] {
        for item in items {
            try requireItem(at: item.placed, using: ops)
            if let replaced = item.replaced { try requireItem(at: replaced.to, using: ops) }
            if let source = item.movedFrom, ops.itemExists(at: source) {
                throw FileUndoError.destinationExists(source.lastPathComponent)
            }
        }
        return try withRollback(using: ops) { journal in
            var updated: [TransferPlacement] = []
            for item in items.reversed() {
                var undoneCopy: URL?
                if let source = item.movedFrom {
                    try journal.move(from: item.placed, to: source)
                } else {
                    undoneCopy = try journal.trash(item.placed)
                }
                if let replaced = item.replaced { try journal.move(from: replaced.to, to: replaced.from) }
                updated.append(TransferPlacement(
                    placed: item.placed,
                    movedFrom: item.movedFrom,
                    replaced: item.replaced,
                    undoneCopy: undoneCopy
                ))
            }
            return updated.reversed()
        }
    }

    static func redo(_ items: [TransferPlacement], using ops: any FileUndoExecutor) throws -> [TransferPlacement] {
        for item in items {
            guard let origin = item.movedFrom ?? item.undoneCopy else { throw FileUndoError.nothingToRedo }
            try requireItem(at: origin, using: ops)
            if let replaced = item.replaced { try requireItem(at: replaced.from, using: ops) }
        }
        return try withRollback(using: ops) { journal in
            var updated: [TransferPlacement] = []
            for item in items {
                guard let origin = item.movedFrom ?? item.undoneCopy else { throw FileUndoError.nothingToRedo }
                var replaced: FileMoveRecord?
                if let original = item.replaced?.from, let trashed = try journal.trash(original) {
                    replaced = FileMoveRecord(from: original, to: trashed)
                }
                try journal.move(from: origin, to: item.placed)
                updated.append(TransferPlacement(placed: item.placed, movedFrom: item.movedFrom, replaced: replaced))
            }
            return updated
        }
    }

    private static func requireItem(at url: URL, using ops: any FileUndoExecutor) throws {
        guard ops.itemExists(at: url) else { throw FileUndoError.sourceMissing(url.lastPathComponent) }
    }

    private struct Journal {
        let ops: any FileUndoExecutor
        var steps: [FileMoveRecord] = []

        mutating func move(from source: URL, to destination: URL) throws {
            try ops.moveExact(from: source, to: destination)
            steps.append(FileMoveRecord(from: source, to: destination))
        }

        mutating func trash(_ url: URL) throws -> URL? {
            guard let trashed = try ops.trashItem(at: url) else { return nil }
            steps.append(FileMoveRecord(from: url, to: trashed))
            return trashed
        }
    }

    private static func withRollback(
        using ops: any FileUndoExecutor,
        _ body: (inout Journal) throws -> [TransferPlacement]
    ) throws -> [TransferPlacement] {
        var journal = Journal(ops: ops)
        do {
            return try body(&journal)
        } catch {
            for step in journal.steps.reversed() { try? ops.moveExact(from: step.to, to: step.from) }
            throw error
        }
    }
}
