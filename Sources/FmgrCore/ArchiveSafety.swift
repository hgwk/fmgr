import Darwin
import Foundation

public enum ArchiveError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedFormat(String)
    case empty(String)
    case unsafePath(String)
    case linkOrSpecialFile(String)
    case tooManyEntries(limit: Int)
    case tooLarge(limitBytes: Int64)
    case unreadableNames
    case encrypted
    case timedOut
    case quarantineFailed(String)
    case toolFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .unsupportedFormat(name): return "\"\(name)\" is not a supported zip or tar archive."
        case let .empty(name): return "\"\(name)\" is empty."
        case let .unsafePath(entry): return "Nothing was extracted: \"\(entry)\" would land outside the destination folder."
        case let .linkOrSpecialFile(entry):
            return "Nothing was extracted: \"\(entry)\" is a link or special file, which Extract Here does not allow. Open the archive in Finder if you trust it."
        case let .tooManyEntries(limit): return "Nothing was extracted: the archive has more than \(limit) items."
        case let .tooLarge(limitBytes):
            let size = ByteCountFormatter.string(fromByteCount: limitBytes, countStyle: .binary)
            return "Nothing was extracted: the contents are larger than \(size)."
        case .unreadableNames: return "Nothing was extracted: file names in the archive are not UTF-8."
        case .encrypted: return "Password-protected archives are not supported."
        case .timedOut: return "The archive took too long to process."
        case let .quarantineFailed(name): return "Nothing was extracted: the download quarantine could not be applied to \"\(name)\"."
        case let .toolFailed(message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return "The archive is damaged or could not be read." }
            return "The archive could not be read: " + String(trimmed.prefix(400)) + (trimmed.count > 400 ? "…" : "")
        }
    }
}

public struct ArchiveLimits: Sendable {
    public var maxEntries = 10_000
    public var maxBytes: Int64 = 2 * 1024 * 1024 * 1024
    /// Listing a compressed tar has to decompress all of it.
    public var listSeconds: TimeInterval = 120
    public var extractSeconds: TimeInterval = 1_800

    public init() {}
}

/// Checks made on an archive's listing before anything is written, and on the extracted files before they are shown.
enum ArchiveSafety {
    private static let allowedFormats = ["ZIP", "tar", "GNU tar", "POSIX ustar", "POSIX pax", "restricted POSIX pax", "Empty file"]
    private static let quarantineName = "com.apple.quarantine"

    static func checkListing(of archive: URL, limits: ArchiveLimits) throws {
        // `--numeric-owner` matters: owner names are free text and could shift the columns.
        // The third `v` adds a last line with the real format, whatever the file extension says.
        let result = try ArchiveToolRunner.run(
            ["--numeric-owner", "-tvvvf", archive.path],
            timeoutSeconds: limits.listSeconds,
            maxOutputBytes: limits.maxEntries * 1_600
        )
        switch result.ending {
        case .exited(0): break
        case .overflowed: throw ArchiveError.tooManyEntries(limit: limits.maxEntries)
        case .timedOut, .stopped: throw ArchiveError.timedOut
        case .exited: throw failure(result.errorText)
        }
        try checkListing(result.output, archiveName: archive.lastPathComponent, limits: limits)
    }

    /// bsdtar escapes newlines in names, so each line is one entry.
    static func checkListing(_ output: Data, archiveName: String, limits: ArchiveLimits) throws {
        var lines = output.split(separator: UInt8(ascii: "\n"))
        let formatPrefix = "Archive Format: "
        guard let last = lines.popLast().map({ String(decoding: $0, as: UTF8.self) }), last.hasPrefix(formatPrefix),
              allowedFormats.contains(where: { last.dropFirst(formatPrefix.count).hasPrefix($0) }) else {
            throw ArchiveError.unsupportedFormat(archiveName)
        }
        guard !lines.isEmpty else { throw ArchiveError.empty(archiveName) }
        guard lines.count <= limits.maxEntries else { throw ArchiveError.tooManyEntries(limit: limits.maxEntries) }

        var total: Int64 = 0
        for bytes in lines {
            guard let line = String(bytes: bytes, encoding: .utf8) else { throw ArchiveError.unreadableNames }
            // mode, links, uid, gid, size, month, day, time or year, name. One space precedes the name, which may start with more.
            let fields = line.split(separator: " ", maxSplits: 7, omittingEmptySubsequences: true)
            // The year column is padded, so the remainder can still start with a space.
            guard let rest = fields.last?.drop(while: { $0 == " " }), fields.count == 8,
                  let space = rest.firstIndex(of: " ") else { throw ArchiveError.toolFailed("") }
            let name = String(rest[space...].dropFirst())
            guard let type = line.first, type == "-" || type == "d" else {
                throw ArchiveError.linkOrSpecialFile(shortened(name))
            }
            guard !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else {
                throw ArchiveError.unsafePath(shortened(name))
            }
            guard let size = Int64(fields[4]), size >= 0 else { throw ArchiveError.toolFailed("") }
            let (sum, overflow) = total.addingReportingOverflow(size)
            guard !overflow, sum <= limits.maxBytes else { throw ArchiveError.tooLarge(limitBytes: limits.maxBytes) }
            total = sum
        }
    }

    static func failure(_ errorText: String) -> ArchiveError {
        errorText.localizedCaseInsensitiveContains("passphrase") ? .encrypted : .toolFailed(errorText)
    }

    private static func shortened(_ name: String) -> String {
        name.count > 200 ? String(name.prefix(200)) + "…" : name
    }

    // MARK: Extracted files

    /// Actual size on disk, because an archive can declare less than it holds.
    static func exceedsLimits(_ root: URL, limits: ArchiveLimits) -> Bool {
        var bytes: Int64 = 0
        var count = 0
        guard let items = FileManager.default.enumerator(atPath: root.path) else { return false }
        while items.nextObject() != nil {
            count += 1
            bytes += (items.fileAttributes?[.size] as? NSNumber)?.int64Value ?? 0
            if bytes > limits.maxBytes + Int64(count) * 4_096 { return true }
        }
        return false
    }

    static func quarantine(of url: URL) -> [UInt8]? {
        let size = getxattr(url.path, quarantineName, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var value = [UInt8](repeating: 0, count: size)
        let read = getxattr(url.path, quarantineName, &value, size, 0, 0)
        return read > 0 ? Array(value.prefix(read)) : nil
    }

    /// Rechecks that only files and folders were written, applies `quarantine` to each, and keeps folders
    /// owner-accessible so they can be moved, undone, and deleted.
    static func seal(_ url: URL, quarantine: [UInt8]?) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let type = info.st_mode & S_IFMT
        guard type == S_IFREG || type == S_IFDIR else { throw ArchiveError.linkOrSpecialFile(url.lastPathComponent) }
        clearArchivedACL(url)
        var mode = info.st_mode & 0o7777
        if type == S_IFDIR, mode & 0o700 != 0o700 {
            mode |= 0o700
            chmod(url.path, mode)
        }
        if let quarantine {
            // Setting an attribute needs write permission, even for the owner.
            let isLocked = mode & 0o200 == 0
            if isLocked { chmod(url.path, mode | 0o200) }
            let status = setxattr(url.path, quarantineName, quarantine, quarantine.count, 0, XATTR_NOFOLLOW)
            if isLocked { chmod(url.path, mode) }
            guard status == 0 else { throw ArchiveError.quarantineFailed(url.lastPathComponent) }
        }
        guard type == S_IFDIR else { return }
        for name in try FileManager.default.contentsOfDirectory(atPath: url.path) {
            try seal(url.appendingPathComponent(name), quarantine: quarantine)
        }
    }

    /// Restored Finder metadata can carry an ACL such as "deny delete", which would block undo and cleanup.
    /// Entries inherited from the destination folder stay.
    private static func clearArchivedACL(_ url: URL) {
        guard let acl = acl_get_link_np(url.path, ACL_TYPE_EXTENDED) else { return }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        guard let text = acl_to_text(acl, nil) else { return }
        defer { acl_free(text) }
        // The first line is a header.
        let entries = String(cString: text).split(separator: "\n").dropFirst()
        guard entries.contains(where: { !$0.contains("inherited") }), let none = acl_init(1) else { return }
        acl_set_link_np(url.path, ACL_TYPE_EXTENDED, none)
        acl_free(UnsafeMutableRawPointer(none))
    }

    /// Deletes a partly written item, including locked files and subfolders marked as unreadable.
    static func removeTree(_ url: URL) {
        let fm = FileManager.default
        if (try? fm.removeItem(at: url)) != nil { return }
        unlock(url)
        try? fm.removeItem(at: url)
    }

    /// Lifts a lock flag or "deny delete" rule from one item. Use only on items this app just wrote.
    static func unlockItem(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return }
        let locks = UInt32(UF_IMMUTABLE | UF_APPEND)
        if info.st_flags & locks != 0 { lchflags(url.path, info.st_flags & ~locks) }
        clearArchivedACL(url)
    }

    private static func unlock(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return }
        unlockItem(url)
        guard info.st_mode & S_IFMT == S_IFDIR else { return }
        chmod(url.path, 0o700)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [] {
            unlock(url.appendingPathComponent(name))
        }
    }
}
