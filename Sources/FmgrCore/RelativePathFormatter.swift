import Foundation

/// Pure NFC-safe relative path formatting against workspace bookmarks, opposite pane, or current folder.
public enum RelativePathFormatter {
    public static func normalize(_ path: String) -> String {
        let expanded = path.hasPrefix("~") ? (path as NSString).expandingTildeInPath : path
        return DirectoryHistory.normalize(expanded).precomposedStringWithCanonicalMapping
    }

    public static func relativePath(
        for path: String,
        base: String,
        allowParentTraversal: Bool = false
    ) -> String? {
        let pathComps = components(of: normalize(path))
        let baseComps = components(of: normalize(base))

        if pathComps == baseComps {
            return "."
        }
        if pathComps.count > baseComps.count,
           Array(pathComps.prefix(baseComps.count)) == baseComps {
            return pathComps.dropFirst(baseComps.count).joined(separator: "/")
        }

        guard allowParentTraversal else { return nil }
        var common = 0
        while common < pathComps.count && common < baseComps.count && pathComps[common] == baseComps[common] {
            common += 1
        }
        guard common >= 1 else { return nil }
        let ups = Array(repeating: "..", count: baseComps.count - common)
        let downs = Array(pathComps.dropFirst(common))
        return (ups + downs).joined(separator: "/")
    }

    public static func formatSelection(
        paths: [String],
        bookmarks: [String],
        otherPanePath: String? = nil,
        currentFolder: String? = nil
    ) -> (text: String, baseLabel: String?) {
        let normalizedPaths = paths.map(normalize)
        guard !normalizedPaths.isEmpty else { return ("", nil) }

        let uniqueBookmarks = Array(Set(bookmarks.map(normalize)))
            .sorted { lhs, rhs in
                let lc = components(of: lhs).count
                let rc = components(of: rhs).count
                if lc != rc { return lc > rc }
                return lhs.count > rhs.count
            }

        for bookmark in uniqueBookmarks {
            if let rels = allContained(normalizedPaths, in: bookmark) {
                return (rels.joined(separator: "\n"), DirectoryHistory.displayTitle(for: bookmark))
            }
        }

        let normalizedCurrent = currentFolder.map(normalize)
        if let otherPanePath, !otherPanePath.isEmpty {
            let normalizedOther = normalize(otherPanePath)
            if normalizedOther != normalizedCurrent,
               let rels = allContained(normalizedPaths, in: normalizedOther) {
                return (rels.joined(separator: "\n"), DirectoryHistory.displayTitle(for: normalizedOther))
            }
        }

        if let normalizedCurrent, !normalizedCurrent.isEmpty,
           let rels = allContained(normalizedPaths, in: normalizedCurrent) {
            return (rels.joined(separator: "\n"), DirectoryHistory.displayTitle(for: normalizedCurrent))
        }

        return (normalizedPaths.joined(separator: "\n"), nil)
    }

    private static func allContained(_ normalizedPaths: [String], in normalizedBase: String) -> [String]? {
        var result: [String] = []
        result.reserveCapacity(normalizedPaths.count)
        for path in normalizedPaths {
            guard let rel = relativePath(for: path, base: normalizedBase, allowParentTraversal: false) else {
                return nil
            }
            result.append(rel)
        }
        return result
    }

    private static func components(of normalizedPath: String) -> [String] {
        if normalizedPath == "/" { return [] }
        return normalizedPath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }
}
