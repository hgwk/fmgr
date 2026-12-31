import Foundation

/// Decides where the other pane goes when one pane moves within its own folder tree (`View → Sync Navigation`).
public enum SyncNavigationPlanner {
    public enum Outcome: Equatable, Sendable {
        /// Not a move into a subfolder or up to an enclosing folder.
        case unrelated
        /// A mirrored move, but the other pane has no such folder or is not at the same subfolder.
        case noMatch
        case mirror(String)
    }

    public static func mirrorDestination(
        from oldPath: String,
        to newPath: String,
        otherPanePath: String,
        exists: (String) -> Bool
    ) -> String? {
        guard case let .mirror(path) = plan(from: oldPath, to: newPath, otherPanePath: otherPanePath, exists: exists) else { return nil }
        return path
    }

    /// `exists` must return true only for directories.
    public static func plan(
        from oldPath: String,
        to newPath: String,
        otherPanePath: String,
        exists: (String) -> Bool
    ) -> Outcome {
        let old = components(oldPath), new = components(newPath), other = components(otherPanePath)
        let destination: [String]
        if new.count > old.count, isPrefix(old, of: new) {
            destination = other + new.dropFirst(old.count)
        } else if old.count > new.count, isPrefix(new, of: old) {
            let left = old.dropFirst(new.count)
            guard other.count >= left.count, zip(other.suffix(left.count), left).allSatisfy(isSameName) else { return .noMatch }
            destination = Array(other.dropLast(left.count))
        } else {
            return .unrelated
        }
        let path = "/" + destination.joined(separator: "/")
        return exists(path) ? .mirror(path) : .noMatch
    }

    private static func components(_ path: String) -> [String] {
        DirectoryHistory.normalize(path).split(separator: "/").map(String.init)
    }

    private static func isPrefix(_ prefix: [String], of path: [String]) -> Bool {
        zip(prefix, path).allSatisfy(isSameName)
    }

    /// Finder and network volumes may spell the same name in NFC or NFD.
    private static func isSameName(_ lhs: String, _ rhs: String) -> Bool {
        lhs.precomposedStringWithCanonicalMapping == rhs.precomposedStringWithCanonicalMapping
    }
}
