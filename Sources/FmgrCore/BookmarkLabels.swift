import Foundation

/// Optional short alias labels shown in the Sidebar while preserving real folder paths and tooltips.
extension WorkspaceState {
    public func bookmarkLabel(for path: String) -> String? {
        let normalized = DirectoryHistory.normalize(path)
        guard let raw = bookmarkLabels?[normalized]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        return raw
    }

    public func bookmarkDisplayTitle(for path: String) -> String {
        bookmarkLabel(for: path) ?? DirectoryHistory.displayTitle(for: path)
    }

    /// Sets, updates, or clears (`nil`/blank) the alias label for an existing bookmark.
    /// Returns `false` if `path` is not bookmarked or the label is unchanged.
    @discardableResult
    public mutating func setBookmarkLabel(_ label: String?, for path: String) -> Bool {
        let normalized = DirectoryHistory.normalize(path)
        guard pinnedFolders.contains(normalized) else { return false }
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let next = (trimmed?.isEmpty == false) ? trimmed : nil
        let current = bookmarkLabels?[normalized]
        if current == next { return false }
        if let next {
            var map = bookmarkLabels ?? [:]
            map[normalized] = next
            bookmarkLabels = map
        } else {
            clearBookmarkLabel(for: normalized)
        }
        return true
    }

    mutating func clearBookmarkLabel(for normalizedPath: String) {
        bookmarkLabels?.removeValue(forKey: normalizedPath)
        if bookmarkLabels?.isEmpty == true { bookmarkLabels = nil }
    }
}
