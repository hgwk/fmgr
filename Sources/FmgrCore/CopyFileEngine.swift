import Darwin
import Foundation

/// Copies between volumes with `copyfile(3)`, which reports bytes and can stop inside a file.
/// Within one volume `FileManager` stays in charge, because it clones or renames without copying data.
///
/// Folders are walked here instead of with `COPYFILE_RECURSIVE`, which copies links after it has finished the folders:
/// that resets folder dates and fails in read-only folders. It can also return 0 after leaving out unreadable files.
enum CopyFileEngine {
    static func isCrossVolume(_ source: URL, directory: URL) -> Bool {
        var from = stat()
        var to = stat()
        guard lstat(source.path, &from) == 0, stat(directory.path, &to) == 0 else { return false }
        return from.st_dev != to.st_dev
    }

    /// Copies to `target`, which must not exist, and leaves nothing behind on failure or cancellation.
    /// `isStaged` writes under a hidden temporary name first, so an unfinished item never carries its real name.
    static func copy(_ source: URL, to target: URL, isStaged: Bool = true, control: TransferControl = .none) throws {
        try place(source, at: target, isStaged: isStaged, total: try totalBytes(of: source, forMove: false, control: control), control: control)
    }

    /// Copies like `copy`, then deletes the source. Anything that would block the deletion is refused before copying.
    static func move(_ source: URL, to target: URL, isStaged: Bool = true, control: TransferControl = .none) throws {
        let name = source.lastPathComponent
        guard !isCrossVolume(source, directory: source.deletingLastPathComponent()) else {
            throw CopyFileError.volumeRoot(name: name)
        }
        let total = try totalBytes(of: source, forMove: true, control: control)
        try place(source, at: target, isStaged: isStaged, total: total, control: control)

        do {
            try FileManager.default.removeItem(at: source)
        } catch {
            // A folder may already be partly deleted, so its copy is the only complete one and must stay.
            var info = stat()
            if lstat(source.path, &info) == 0, info.st_mode & S_IFMT != S_IFDIR {
                ArchiveSafety.removeTree(target)
                throw CopyFileError.sourceNotRemovable(name: name)
            }
            throw CopyFileError.sourceNotFullyRemoved(name: name, copyPath: target.path, reason: error.localizedDescription)
        }
    }

    private static func place(_ source: URL, at target: URL, isStaged: Bool, total: Int64, control: TransferControl) throws {
        // `copyfile` would copy into an existing folder instead of failing.
        guard !exists(target) else { throw FileOperationError.alreadyExists(target.lastPathComponent) }
        let written = isStaged
            ? target.deletingLastPathComponent().appendingPathComponent(".fmgr-copy-\(UUID().uuidString)")
            : target
        do {
            let progress = CopyFileProgress(total: total, control: control)
            try copyTree(source, to: written, progress: progress)
            progress.finish()
            if isStaged { try publish(written, as: target, source: source) }
        } catch {
            ArchiveSafety.removeTree(written)
            throw error
        }
    }

    private static func copyTree(_ source: URL, to destination: URL, progress: CopyFileProgress) throws {
        try walk(source) { entry, kind in
            if progress.isCancelled { throw CopyFileError.cancelled }
            let from = entry.pointee.fts_path!
            // Built from raw bytes, so names that are not valid UTF-8 survive.
            let suffix = UnsafeBufferPointer(start: from + strlen(source.path), count: strlen(from) - strlen(source.path))
            let to = destination.path.utf8.map { CChar(bitPattern: $0) } + suffix + [0]
            let name = (String(cString: from) as NSString).lastPathComponent

            let code: Int32
            switch kind {
            case FTS_D: code = mkdir(to, 0o700) == 0 ? 0 : errno
            // After its contents, so filling the folder cannot change its dates or be blocked by its permissions.
            case FTS_DP: code = copyfile(from, to, nil, copyfile_flags_t(COPYFILE_METADATA | COPYFILE_NOFOLLOW)) == 0 ? 0 : errno
            case FTS_DNR, FTS_ERR, FTS_NS: code = entry.pointee.fts_errno
            default: code = progress.copyFile(from, to)
            }
            if progress.isCancelled && code == ECANCELED { throw CopyFileError.cancelled }
            guard code == 0 else { throw CopyFileError.failed(name: name, reason: reason(code)) }
        }
    }

    /// Renames the finished copy. Uses atomic `RENAME_EXCL` so a racing destination is never overwritten.
    /// Locks, "deny delete" ACLs, or a read-only mode on the staged folder (macOS 15 rejects renaming a 0555 dir)
    /// are lifted temporarily and restored via `COPYFILE_SECURITY`.
    private static func publish(_ staged: URL, as target: URL, source: URL) throws {
        if renamex_np(staged.path, target.path, UInt32(RENAME_EXCL)) == 0 { return }
        if errno == EEXIST { throw FileOperationError.alreadyExists(target.lastPathComponent) }
        ArchiveSafety.unlockItem(staged)
        var info = stat()
        if lstat(staged.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o200 == 0 {
            chmod(staged.path, (info.st_mode & 0o7777) | 0o200)
        }
        guard renamex_np(staged.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST { throw FileOperationError.alreadyExists(target.lastPathComponent) }
            throw CopyFileError.failed(name: source.lastPathComponent, reason: reason(code))
        }
        guard copyfile(source.path, target.path, nil, copyfile_flags_t(COPYFILE_SECURITY | COPYFILE_NOFOLLOW)) == 0 else {
            let code = errno
            ArchiveSafety.removeTree(target)
            throw CopyFileError.failed(name: source.lastPathComponent, reason: reason(code))
        }
    }

    /// For a move, also refuses anything that would block deleting the source, so it is never left half deleted.
    private static func totalBytes(of source: URL, forMove: Bool, control: TransferControl) throws -> Int64 {
        let locks = UInt32(UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND)
        var bytes: Int64 = 0
        try walk(source) { entry, kind in
            if control.isCancelled() { throw CopyFileError.cancelled }
            // Unreadable items are left for the copy to report.
            guard ![FTS_DP, FTS_DNR, FTS_ERR, FTS_NS].contains(kind), let info = entry.pointee.fts_statp?.pointee else { return }
            if info.st_mode & S_IFMT == S_IFREG { bytes += info.st_size }
            guard forMove else { return }
            let path = entry.pointee.fts_path!
            if info.st_flags & locks != 0 {
                throw CopyFileError.locked(name: (String(cString: path) as NSString).lastPathComponent)
            }
            if faccessat(AT_FDCWD, path, _DELETE_OK, AT_SYMLINK_NOFOLLOW) != 0, [EACCES, EPERM, EROFS].contains(errno) {
                throw CopyFileError.sourceNotRemovable(name: (String(cString: path) as NSString).lastPathComponent)
            }
        }
        return bytes
    }

    /// Visits the item and everything in it without following links. Folders come twice: before and after their contents.
    private static func walk(_ root: URL, _ visit: (UnsafeMutablePointer<FTSENT>, Int32) throws -> Void) throws {
        let path = strdup(root.path)
        defer { free(path) }
        guard let stream = fts_open([path, nil], FTS_PHYSICAL | FTS_NOCHDIR, nil) else {
            throw CopyFileError.failed(name: root.lastPathComponent, reason: reason(errno))
        }
        defer { fts_close(stream) }
        errno = 0
        while let entry = fts_read(stream) {
            try visit(entry, Int32(entry.pointee.fts_info))
            errno = 0
        }
        // A null entry with an error means the walk broke off early.
        guard errno == 0 else { throw CopyFileError.failed(name: root.lastPathComponent, reason: reason(errno)) }
    }

    private static func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private static func reason(_ code: Int32) -> String { String(cString: strerror(code)) }
}
