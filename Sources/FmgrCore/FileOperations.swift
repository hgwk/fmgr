import Foundation

public enum FileOperations {
    public static func validateFileName(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\0") else {
            throw FileOperationError.invalidName(raw)
        }
        return trimmed
    }

    public static func isDescendant(_ candidate: URL, of ancestor: URL) -> Bool {
        let parent = DirectoryHistory.normalize(ancestor.path)
        let child = DirectoryHistory.normalize(candidate.path)
        if child == parent { return true }
        if parent == "/" { return false }
        return child.hasPrefix(parent + "/")
    }

    public static func uniqueDestinationURL(
        for sourceName: String,
        in directory: URL,
        exists: (URL) -> Bool
    ) -> URL {
        let direct = directory.appendingPathComponent(sourceName)
        if !exists(direct) { return direct }

        let (stem, ext) = splitName(sourceName)
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        let firstCopy = directory.appendingPathComponent("\(stem) copy\(suffix)")
        if !exists(firstCopy) { return firstCopy }

        var counter = 2
        while true {
            let candidate = directory.appendingPathComponent("\(stem) copy \(counter)\(suffix)")
            if !exists(candidate) { return candidate }
            counter += 1
        }
    }

    private static func splitName(_ name: String) -> (stem: String, ext: String) {
        let ns = name as NSString
        // Preserve leading dot for dotfiles without an additional extension (e.g. ".gitignore").
        if name.hasPrefix(".") && !name.dropFirst().contains(".") {
            return (name, "")
        }
        let ext = ns.pathExtension
        if ext.isEmpty {
            return (name, "")
        }
        let stem = ns.deletingPathExtension
        return (stem, ext)
    }

    public static func copyItems(
        _ sources: [URL],
        toDirectory destination: URL,
        using engine: any FileSystemEngine = LocalFileSystemEngine()
    ) throws -> [URL] {
        try sources.map { try engine.copyItem(at: $0, toDirectory: destination) }
    }

    public static func moveItems(
        _ sources: [URL],
        toDirectory destination: URL,
        using engine: any FileSystemEngine = LocalFileSystemEngine()
    ) throws -> [URL] {
        try sources.map { try engine.moveItem(at: $0, toDirectory: destination) }
    }

    public static func moveItemsWithRecords(
        _ sources: [URL],
        toDirectory destination: URL,
        using engine: any FileSystemEngine = LocalFileSystemEngine()
    ) throws -> (urls: [URL], records: [FileMoveRecord]) {
        var urls: [URL] = []
        var records: [FileMoveRecord] = []
        for source in sources {
            let dest = try engine.moveItem(at: source, toDirectory: destination)
            urls.append(dest)
            if DirectoryHistory.normalize(source.path) != DirectoryHistory.normalize(dest.path) {
                records.append(FileMoveRecord(from: source, to: dest))
            }
        }
        return (urls, records)
    }

    public static func trashItems(
        _ sources: [URL],
        using engine: any FileSystemEngine = LocalFileSystemEngine()
    ) throws {
        for url in sources {
            _ = try engine.trashItem(at: url)
        }
    }

    public static func trashItemsWithRecords(
        _ sources: [URL],
        using engine: any FileSystemEngine = LocalFileSystemEngine()
    ) throws -> [FileMoveRecord] {
        var records: [FileMoveRecord] = []
        for url in sources {
            if let trashed = try engine.trashItem(at: url) {
                records.append(FileMoveRecord(from: url, to: trashed))
            }
        }
        return records
    }
}
