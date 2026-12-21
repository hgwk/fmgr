import Foundation

public struct BookmarkTreeNode: Equatable, Sendable {
    public let path: String
    public let sectionIndex: Int
    public let parentPath: String?
    public let depth: Int
    public let hasChildren: Bool
    public let isCollapsed: Bool

    public init(
        path: String,
        sectionIndex: Int,
        parentPath: String?,
        depth: Int,
        hasChildren: Bool,
        isCollapsed: Bool
    ) {
        self.path = path
        self.sectionIndex = sectionIndex
        self.parentPath = parentPath
        self.depth = depth
        self.hasChildren = hasChildren
        self.isCollapsed = isCollapsed
    }
}

public enum BookmarkTree {
    public static func canonicalKey(_ path: String) -> String {
        var key = DirectoryHistory.normalize(path).precomposedStringWithCanonicalMapping
        while key.count > 1 && key.hasSuffix("/") {
            key.removeLast()
        }
        return key.isEmpty ? "/" : key
    }

    public static func isStrictAncestor(_ ancestorKey: String, of childKey: String) -> Bool {
        if ancestorKey == "/" {
            return childKey != "/" && childKey.hasPrefix("/")
        }
        return childKey.hasPrefix(ancestorKey + "/")
    }

    /// Builds a DFS pre-order tree view over a flat section's bookmarks without modifying `paths`.
    /// Intermediate missing folders are skipped; nearest strict ancestor inside `paths` becomes parent.
    public static func build(
        paths: [String],
        autoNest: Bool,
        collapsed: Set<String>
    ) -> [BookmarkTreeNode] {
        guard autoNest, !paths.isEmpty else {
            return paths.enumerated().map { idx, path in
                BookmarkTreeNode(path: path, sectionIndex: idx, parentPath: nil, depth: 0, hasChildren: false, isCollapsed: false)
            }
        }

        let keys = paths.map(canonicalKey)
        let normalizedCollapsed = Set(collapsed.map(canonicalKey))

        var parentIndex = Array<Int?>(repeating: nil, count: paths.count)
        var childrenIndices = Array(repeating: [Int](), count: paths.count)

        for i in paths.indices {
            let childKey = keys[i]
            var bestParent: Int?
            var bestLength = -1
            for j in paths.indices where j != i {
                let candidateKey = keys[j]
                if isStrictAncestor(candidateKey, of: childKey), candidateKey.count > bestLength {
                    bestParent = j
                    bestLength = candidateKey.count
                }
            }
            if let bestParent {
                parentIndex[i] = bestParent
                childrenIndices[bestParent].append(i)
            }
        }

        var result: [BookmarkTreeNode] = []
        func visit(_ idx: Int, depth: Int) {
            let hasChildren = !childrenIndices[idx].isEmpty
            let isCollapsed = hasChildren && normalizedCollapsed.contains(keys[idx])
            let parentPath = parentIndex[idx].map { paths[$0] }
            result.append(BookmarkTreeNode(
                path: paths[idx],
                sectionIndex: idx,
                parentPath: parentPath,
                depth: depth,
                hasChildren: hasChildren,
                isCollapsed: isCollapsed
            ))
            guard !isCollapsed else { return }
            for child in childrenIndices[idx] {
                visit(child, depth: depth + 1)
            }
        }

        for idx in paths.indices where parentIndex[idx] == nil {
            visit(idx, depth: 0)
        }
        return result
    }
}

extension SessionController {
    public var autoNestBookmarksEnabled: Bool {
        activeWorkspace.autoNestBookmarks ?? true
    }

    public func toggleAutoNestBookmarks() {
        mutateWorkspace { ws in
            ws.autoNestBookmarks = !(ws.autoNestBookmarks ?? true)
        }
    }

    public func isBookmarkCollapsed(_ path: String) -> Bool {
        let key = BookmarkTree.canonicalKey(path)
        return (activeWorkspace.collapsedBookmarkPaths ?? []).contains {
            BookmarkTree.canonicalKey($0) == key
        }
    }

    public func toggleBookmarkCollapsed(_ path: String) {
        let key = BookmarkTree.canonicalKey(path)
        mutateWorkspace { ws in
            var keys = (ws.collapsedBookmarkPaths ?? []).map(BookmarkTree.canonicalKey)
            if let idx = keys.firstIndex(of: key) {
                keys.remove(at: idx)
            } else {
                keys.append(key)
            }
            ws.collapsedBookmarkPaths = keys.isEmpty ? nil : keys
        }
    }
}
