import Foundation

/// What was selected in each folder when a tab last left it. Kept in memory only, never saved.
public struct FolderSelectionMemory: Equatable, Sendable {
    public static let maxFolders = 100

    private struct Entry: Equatable, Sendable {
        let folderKey: String
        let paths: [String]
    }

    /// Oldest departure first.
    private var entries: [Entry] = []

    public init() {}

    public var folderCount: Int { entries.count }

    /// Leaving a folder with nothing selected forgets its earlier selection.
    public mutating func record(_ paths: [String], for folder: String) {
        let key = SelectionPatternMatcher.canonicalPathKey(folder)
        entries.removeAll { $0.folderKey == key }
        guard !paths.isEmpty else { return }
        entries.append(Entry(folderKey: key, paths: paths))
        if entries.count > Self.maxFolders { entries.removeFirst(entries.count - Self.maxFolders) }
    }

    public func paths(for folder: String) -> [String] {
        let key = SelectionPatternMatcher.canonicalPathKey(folder)
        return entries.last { $0.folderKey == key }?.paths ?? []
    }
}
