import Foundation

/// One item's tags before and after an edit, kept so Undo and Redo restore them exactly.
public struct FinderTagChange: Equatable, Sendable {
    public let url: URL
    public let before: [FinderTag]
    public let after: [FinderTag]

    public init(url: URL, before: [FinderTag], after: [FinderTag]) {
        self.url = url
        self.before = before
        self.after = after
    }

    var reversed: FinderTagChange { FinderTagChange(url: url, before: after, after: before) }

    /// Edits each item from its tags on disk. Items that fail are skipped, and the first error is returned.
    public static func edit(
        _ urls: [URL],
        _ transform: ([FinderTag]) -> [FinderTag]
    ) -> (changes: [FinderTagChange], error: Error?) {
        var changes: [FinderTagChange] = []
        var firstError: Error?
        for url in urls {
            let before = FinderTags.read(path: url.path)
            let after = transform(before)
            guard after != before else { continue }
            do {
                try FinderTags.write(after, path: url.path)
                changes.append(FinderTagChange(url: url, before: before, after: after))
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        return (changes, firstError)
    }

    /// Writes every `after`, or puts back what it changed and throws.
    static func applyAll(_ changes: [FinderTagChange], using ops: any FileUndoExecutor) throws {
        for change in changes where !ops.itemExists(at: change.url) {
            throw FileUndoError.sourceMissing(change.url.lastPathComponent)
        }
        var done: [FinderTagChange] = []
        do {
            for change in changes {
                try ops.setTags(change.after, at: change.url)
                done.append(change)
            }
        } catch {
            for change in done.reversed() { try? ops.setTags(change.before, at: change.url) }
            throw error
        }
    }
}

extension FileUndoExecutor {
    public func setTags(_ tags: [FinderTag], at url: URL) throws {
        try FinderTags.write(tags, path: url.path)
    }
}
