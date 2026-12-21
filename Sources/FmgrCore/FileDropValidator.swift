import Foundation

public enum DropAction: Equatable, Sendable {
    case move
    case copy
}

public enum FileDropValidator {
    public static func validSources(
        from rawURLs: [URL],
        into destination: URL,
        action: DropAction
    ) -> [URL] {
        let destPath = normalizedPath(destination)
        var seen = Set<String>()
        var accepted: [URL] = []

        for url in rawURLs where url.isFileURL {
            let sourcePath = normalizedPath(url)
            guard seen.insert(sourcePath).inserted else { continue }
            // Never allow dropping a folder into itself or any of its descendants.
            if sourcePath == destPath || isDescendant(destPath, of: sourcePath) {
                continue
            }
            // Moving an item into its own parent is a no-op; copying creates a duplicate ("copy").
            if action == .move && parentPath(of: sourcePath) == destPath {
                continue
            }
            accepted.append(URL(fileURLWithPath: DirectoryHistory.normalize(url.path)))
        }
        return accepted
    }

    public static func resolveAction(
        sourceAllowsMove: Bool,
        optionKeyHeld: Bool,
        sources: [URL],
        destination: URL
    ) -> DropAction {
        if !sourceAllowsMove || optionKeyHeld {
            return .copy
        }
        if sources.contains(where: { isCrossVolume($0, destination: destination) }) {
            return .copy
        }
        return .move
    }

    public static func isCrossVolume(_ source: URL, destination: URL) -> Bool {
        let srcVol = try? source.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let dstVol = try? destination.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard let srcVol, let dstVol else { return false }
        return !srcVol.isEqual(dstVol)
    }

    private static func normalizedPath(_ url: URL) -> String {
        var path = url.standardizedFileURL.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path.isEmpty ? "/" : path
    }

    private static func parentPath(of normalizedPath: String) -> String? {
        guard normalizedPath != "/" else { return nil }
        let parent = URL(fileURLWithPath: normalizedPath).deletingLastPathComponent().path
        return DirectoryHistory.normalize(parent)
    }

    private static func isDescendant(_ candidate: String, of ancestor: String) -> Bool {
        if candidate == ancestor { return true }
        if ancestor == "/" { return false }
        return candidate.hasPrefix(ancestor + "/")
    }
}
