import Foundation

/// Lightweight single-list bookmark indicator metadata (`--mark <tag>`).
/// Tracks `autoAdded` so removing a mark clears auto-added entries while preserving manual bookmarks.
public struct BookmarkMark: Codable, Equatable, Sendable {
    public var tag: String
    public var autoAdded: Bool

    public init(tag: String, autoAdded: Bool) {
        self.tag = Self.normalizeTag(tag) ?? ""
        self.autoAdded = autoAdded
    }

    public static func normalizeTag(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

extension WorkspaceState {
    public func bookmarkMark(for path: String) -> BookmarkMark? {
        let normalized = DirectoryHistory.normalize(path)
        return bookmarkMarks?[normalized]
    }

    /// Returns bookmarks carrying `tag` (case-insensitive), preserving `pinnedFolders` order.
    public func bookmarks(withMark tag: String) -> [String] {
        guard let normTag = BookmarkMark.normalizeTag(tag), let marks = bookmarkMarks else { return [] }
        return pinnedFolders
            .map(DirectoryHistory.normalize)
            .filter { marks[$0]?.tag == normTag }
    }

    /// Attaches `tag` to `path`, adding the bookmark (`autoAdded: true`) if absent.
    /// Existing manual bookmarks keep `autoAdded: false`. Returns `false` if blank or already tagged identically.
    @discardableResult
    public mutating func addBookmark(_ path: String, mark tag: String) -> Bool {
        guard let normTag = BookmarkMark.normalizeTag(tag) else { return false }
        let normalized = DirectoryHistory.normalize(path)
        var marks = bookmarkMarks ?? [:]

        if pinnedFolders.contains(normalized) {
            if let existing = marks[normalized] {
                if existing.tag == normTag { return false }
                marks[normalized] = BookmarkMark(tag: normTag, autoAdded: existing.autoAdded)
            } else {
                marks[normalized] = BookmarkMark(tag: normTag, autoAdded: false)
            }
            bookmarkMarks = marks
            return true
        }

        pinnedFolders.append(normalized)
        marks[normalized] = BookmarkMark(tag: normTag, autoAdded: true)
        bookmarkMarks = marks
        return true
    }

    /// Removes `tag` from `path` only when its current mark matches `tag` (case-insensitive).
    /// Removes the bookmark entry only if `autoAdded == true`; manual bookmarks are preserved unmarked.
    @discardableResult
    public mutating func removeBookmark(_ path: String, withMark tag: String) -> Bool {
        guard let normTag = BookmarkMark.normalizeTag(tag) else { return false }
        let normalized = DirectoryHistory.normalize(path)
        guard let existing = bookmarkMarks?[normalized], existing.tag == normTag else { return false }

        bookmarkMarks?.removeValue(forKey: normalized)
        if bookmarkMarks?.isEmpty == true { bookmarkMarks = nil }

        if existing.autoAdded {
            pinnedFolders.removeAll { DirectoryHistory.normalize($0) == normalized }
            bookmarkSectionByPath?.removeValue(forKey: normalized)
            if bookmarkSectionByPath?.isEmpty == true { bookmarkSectionByPath = nil }
        }
        return true
    }
}
