import Darwin
import Foundation

/// `Compress` and `Extract Here`. Both work in a hidden item inside the destination folder and then rename it into
/// place, so a failure leaves nothing behind and an existing item is never overwritten.
public enum ArchiveService {
    /// Compound extensions come first, so `a.tar.gz` becomes `a` and not `a.tar`.
    private static let extensions = [".tar.gz", ".tar.bz2", ".tar.xz", ".tgz", ".tbz2", ".txz", ".tar", ".zip"]

    public static func canExtract(_ url: URL) -> Bool {
        archiveStem(url.lastPathComponent) != nil
    }

    /// The name without its archive extension, or nil when the extension is not supported.
    static func archiveStem(_ name: String) -> String? {
        let lowered = name.lowercased()
        guard let match = extensions.first(where: { lowered.hasSuffix($0) }), name.count > match.count else { return nil }
        return String(name.dropLast(match.count))
    }

    /// Links are stored as links, never followed.
    public static func compress(items: [URL], in directory: URL) throws -> URL {
        guard let first = items.first else { throw StashError.noExistingItems }
        for item in items where !itemExists(item) {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: item.path])
        }
        let staged = directory.appendingPathComponent(".fmgr-compress-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: staged) }
        let parents = Set(items.map { DirectoryHistory.normalize($0.deletingLastPathComponent().path) })
        if let parent = parents.first, parents.count == 1 {
            try StashState.writeZip(names: items.map(\.lastPathComponent), in: URL(fileURLWithPath: parent), to: staged)
        } else {
            try StashState.createZip(from: items.map(\.path), to: staged)
        }
        let stem = items.count > 1 ? "Archive" : isPlainFolder(first) ? first.lastPathComponent : splitName(first).stem
        return try land(staged, stem: stem, ext: "zip", in: directory)
    }

    /// Returns the single top-level item, or a folder named after the archive when it holds several.
    public static func extract(
        archive: URL,
        in directory: URL,
        limits: ArchiveLimits = ArchiveLimits()
    ) throws -> URL {
        let source = archive.resolvingSymlinksInPath()
        guard let stem = archiveStem(archive.lastPathComponent) else {
            throw ArchiveError.unsupportedFormat(archive.lastPathComponent)
        }
        try ArchiveSafety.checkListing(of: source, limits: limits)
        let quarantine = ArchiveSafety.quarantine(of: source)

        let fm = FileManager.default
        let staged = directory.appendingPathComponent(".fmgr-extract-\(UUID().uuidString)", isDirectory: true)
        defer { ArchiveSafety.removeTree(staged) }
        do {
            try unpack(source, into: staged, limits: limits, restoringMetadata: true)
        } catch let ArchiveError.toolFailed(message) where message.contains("Failed to restore metadata") {
            // Damaged Finder metadata must not block the files themselves.
            ArchiveSafety.removeTree(staged)
            try unpack(source, into: staged, limits: limits, restoringMetadata: false)
        }
        try ArchiveSafety.seal(staged, quarantine: quarantine)
        guard !ArchiveSafety.exceedsLimits(staged, limits: limits) else {
            throw ArchiveError.tooLarge(limitBytes: limits.maxBytes)
        }

        let macMetadata = "__MACOSX"
        let names = try fm.contentsOfDirectory(atPath: staged.path)
        let roots = names.filter { $0 != macMetadata }
        guard let first = roots.first else { throw ArchiveError.empty(archive.lastPathComponent) }
        if names.count > roots.count { try fm.removeItem(at: staged.appendingPathComponent(macMetadata)) }
        guard roots.count == 1 else { return try land(staged, stem: stem, ext: "", in: directory) }
        let root = staged.appendingPathComponent(first)
        let (rootStem, ext) = isPlainFolder(root) ? (first, "") : splitName(root)
        return try land(root, stem: rootStem, ext: ext, in: directory)
    }

    private static func unpack(_ archive: URL, into folder: URL, limits: ArchiveLimits, restoringMetadata: Bool) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        // Without a passphrase argument bsdtar would ask on the terminal and wait. `--no-same-permissions` is left out
        // because it also drops Finder tags; bsdtar applies the umask and clears setuid by default.
        var arguments = ["-x", "--no-same-owner", "--no-acls", "--no-fflags", "--passphrase", "fmgr"]
        if !restoringMetadata { arguments.append("--no-mac-metadata") }
        let result = try ArchiveToolRunner.run(
            arguments + ["-f", archive.path, "-C", folder.path],
            timeoutSeconds: limits.extractSeconds,
            shouldStop: { ArchiveSafety.exceedsLimits(folder, limits: limits) }
        )
        switch result.ending {
        case .exited(0): return
        case .stopped: throw ArchiveError.tooLarge(limitBytes: limits.maxBytes)
        case .timedOut: throw ArchiveError.timedOut
        case .exited, .overflowed: throw ArchiveSafety.failure(result.errorText)
        }
    }

    // MARK: Names

    /// Moves `item` to `stem.ext`, or `stem 2.ext`, `stem 3.ext`, … when that name is taken.
    private static func land(_ item: URL, stem: String, ext: String, in directory: URL) throws -> URL {
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        var target = directory.appendingPathComponent(stem + suffix)
        var counter = 2
        while itemExists(target) {
            target = directory.appendingPathComponent("\(stem) \(counter)\(suffix)")
            counter += 1
        }
        try FileManager.default.moveItem(at: item, to: target)
        return target
    }

    /// Also true for a broken link, which `fileExists` would miss.
    private static func itemExists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    /// False for a package such as `Demo.app`, whose extension has to stay last.
    private static func isPlainFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    private static func splitName(_ url: URL) -> (stem: String, ext: String) {
        FileOperations.splitName(url.lastPathComponent)
    }
}
