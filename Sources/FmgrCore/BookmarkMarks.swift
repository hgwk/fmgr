import Foundation

/// Canonical preset names and `#rrggbb` hex helpers for bookmark `--mark` indicator dots.
public enum BookmarkMarkColor {
    public static let allPresets = ["cobalt", "green", "orange", "red", "mint", "purple", "pink", "gray"]

    private static let aliases: [String: String] = [
        "blue": "cobalt",
        "amber": "orange",
        "violet": "purple",
        "grey": "gray",
    ]

    public static func isResetKeyword(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower == "default" || lower == "clear"
    }

    public static func normalize(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else { return nil }
        if allPresets.contains(trimmed) { return trimmed }
        if let mapped = aliases[trimmed] { return mapped }
        let hex = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard hex.count == 6, hex.utf8.allSatisfy({ b in
            (48...57).contains(b) || (97...102).contains(b)
        }) else { return nil }
        return "#\(hex)"
    }

    public static func defaultPreset(forTag tag: String) -> String {
        switch BookmarkMark.normalizeTag(tag) ?? "" {
        case "active": return "cobalt"
        case "hold", "paused", "warn": return "orange"
        case "done", "ok": return "green"
        default: return "gray"
        }
    }

    public static func resolved(tag: String, itemColor: String?, tagColors: [String: String]?) -> String {
        if let item = normalize(itemColor) { return item }
        if let normTag = BookmarkMark.normalizeTag(tag), let tagColor = normalize(tagColors?[normTag]) {
            return tagColor
        }
        return defaultPreset(forTag: tag)
    }

    public static func presetDescription() -> String {
        allPresets.joined(separator: ", ")
    }
}

/// Lightweight single-list bookmark indicator metadata (`--mark <tag>`).
/// Tracks `autoAdded` so removing a mark clears auto-added entries while preserving manual bookmarks.
public struct BookmarkMark: Codable, Equatable, Sendable {
    public var tag: String
    public var autoAdded: Bool
    public var color: String?

    public init(tag: String, autoAdded: Bool, color: String? = nil) {
        self.tag = Self.normalizeTag(tag) ?? ""
        self.autoAdded = autoAdded
        self.color = BookmarkMarkColor.normalize(color)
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

    /// Attaches `tag` (and optional color override) to `path`, adding the bookmark (`autoAdded: true`) if absent.
    /// Existing manual bookmarks keep `autoAdded: false`. Returns `false` if blank or completely unchanged.
    @discardableResult
    public mutating func addBookmark(
        _ path: String,
        mark tag: String,
        color: String? = nil,
        resetColor: Bool = false
    ) -> Bool {
        guard let normTag = BookmarkMark.normalizeTag(tag) else { return false }
        let normColor = resetColor ? nil : BookmarkMarkColor.normalize(color)
        let normalized = DirectoryHistory.normalize(path)
        var marks = bookmarkMarks ?? [:]

        if pinnedFolders.contains(normalized) {
            if let existing = marks[normalized] {
                let nextColor: String?
                if resetColor { nextColor = nil }
                else if let normColor { nextColor = normColor }
                else if existing.tag == normTag { nextColor = existing.color }
                else { nextColor = nil }
                if existing.tag == normTag && existing.color == nextColor { return false }
                marks[normalized] = BookmarkMark(tag: normTag, autoAdded: existing.autoAdded, color: nextColor)
            } else {
                marks[normalized] = BookmarkMark(tag: normTag, autoAdded: false, color: normColor)
            }
            bookmarkMarks = marks
            return true
        }

        pinnedFolders.append(normalized)
        marks[normalized] = BookmarkMark(tag: normTag, autoAdded: true, color: normColor)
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
            clearBookmarkLabel(for: normalized)
        }
        return true
    }
}
