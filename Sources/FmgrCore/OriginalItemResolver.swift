import Darwin
import Foundation

public enum OriginalItemError: Error, LocalizedError, Equatable, Sendable {
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case let .notFound(target): return "Original item not found: \(target)"
        }
    }
}

/// Finds the item that a symlink or Finder alias points to.
public enum OriginalItemResolver {
    public static func isLink(_ url: URL) -> Bool {
        // `isAliasFile` is true for symlinks as well as Finder aliases, broken or not.
        (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true
    }

    /// Follows the whole chain of symlinks, or the Finder alias, without showing UI or mounting a volume.
    public static func resolve(_ link: URL) throws -> URL {
        if let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) {
            // `realpath` handles `..` correctly even when the link's own folder is reached through a symlink.
            guard let resolved = realpath(link.path, nil) else { throw OriginalItemError.notFound(destination) }
            defer { free(resolved) }
            return URL(fileURLWithPath: String(cString: resolved))
        }
        guard let original = try? URL(resolvingAliasFileAt: link, options: [.withoutUI, .withoutMounting]),
              FileManager.default.fileExists(atPath: original.path) else {
            throw OriginalItemError.notFound(storedAliasPath(link) ?? link.lastPathComponent)
        }
        return original
    }

    private static func storedAliasPath(_ alias: URL) -> String? {
        guard let bookmark = try? URL.bookmarkData(withContentsOf: alias) else { return nil }
        return URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: bookmark)?.path
    }
}
