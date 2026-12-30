import Foundation

/// Identifies what a view last displayed, so a selection is never carried into another tab or folder.
public struct SelectionContext: Equatable, Sendable {
    public let tabID: UUID
    public let folder: String
    public let sortKey: FileSortKey
    public let sortAscending: Bool
    public let isGroupedByDate: Bool

    public init(tab: TabState, folder: String? = nil) {
        self.tabID = tab.id
        self.folder = DirectoryHistory.normalize(folder ?? tab.currentPath)
        self.sortKey = tab.sortKey
        self.sortAscending = tab.sortAscending
        self.isGroupedByDate = tab.isGroupedByDate
    }

    public func isSameFolder(as other: SelectionContext?) -> Bool {
        tabID == other?.tabID && folder == other?.folder
    }
}

public enum SelectionRestoreMode: Equatable, Sendable {
    /// Select one requested path (paste, rename, navigation) and scroll to it.
    case explicit(path: String?)
    /// Keep these items selected; the caller decides whether to scroll.
    case preserveMulti(paths: [String])

    public var paths: [String] {
        switch self {
        case let .explicit(path): return path.map { [$0] } ?? []
        case let .preserveMulti(paths): return paths
        }
    }

    public var isExplicit: Bool {
        if case .explicit = self { return true }
        return false
    }
}

/// Pure NFC-safe rules for what stays selected when a folder listing is refreshed.
public enum SelectionRestorer {
    /// Previously selected paths that are still visible, in display order without duplicates.
    public static func survivingPaths(previousSelected: [String], visibleEntries: [FileEntry]) -> [String] {
        guard !previousSelected.isEmpty else { return [] }
        var remaining = Set(previousSelected.map(SelectionPatternMatcher.canonicalPathKey))
        // Normalizing every path is slow in large folders, so match on the filename first.
        let names = Set(remaining.map { ($0 as NSString).lastPathComponent })
        return visibleEntries.compactMap { entry in
            guard names.contains(entry.url.lastPathComponent.precomposedStringWithCanonicalMapping),
                  remaining.remove(SelectionPatternMatcher.canonicalPathKey(entry.path)) != nil else { return nil }
            return entry.path
        }
    }

    /// A visible `targetPath` outside the live selection is a new request; otherwise the live selection wins.
    /// `remembered` is what was selected when this folder was last left; it only applies when arriving from another one.
    public static func mode(
        targetPath: String?,
        liveSelected: [String],
        visibleEntries: [FileEntry],
        isSameFolder: Bool,
        remembered: [String] = []
    ) -> SelectionRestoreMode {
        let target = targetPath.flatMap {
            survivingPaths(previousSelected: [$0], visibleEntries: visibleEntries).first
        }
        guard isSameFolder else {
            let restored = survivingPaths(previousSelected: remembered, visibleEntries: visibleEntries)
            if let target, !contains(target, in: restored) { return .explicit(path: target) }
            return restored.count > 1 ? .preserveMulti(paths: restored) : .explicit(path: restored.first)
        }
        if let target, !contains(target, in: liveSelected) { return .explicit(path: target) }
        return .preserveMulti(paths: survivingPaths(previousSelected: liveSelected, visibleEntries: visibleEntries))
    }

    /// Replacement for a stored anchor that just left the selection; without it, a deleted anchor that
    /// reappears would look like a new request and collapse the surviving selection.
    public static func replacementAnchor(current: String?, liveSelected: [String], surviving: [String]) -> String? {
        guard let current, let first = surviving.first,
              contains(current, in: liveSelected), !contains(current, in: surviving) else { return nil }
        return first
    }

    private static func contains(_ path: String, in paths: [String]) -> Bool {
        let key = SelectionPatternMatcher.canonicalPathKey(path)
        return paths.contains { SelectionPatternMatcher.canonicalPathKey($0) == key }
    }
}
