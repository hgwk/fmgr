import Darwin
import Foundation

private struct ScannedItem: Sendable {
    let relativePath: String
    let entry: FileEntry
}

/// Bounded, symlink-safe recursive directory diff comparing NFC-normalized relative POSIX paths.
public enum DirectoryDiffRecursive {
    private static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .ubiquitousItemDownloadingStatusKey,
    ]

    public static func compare(
        leftRoot: URL,
        rightRoot: URL,
        options: RecursiveDiffOptions = RecursiveDiffOptions()
    ) -> RecursiveDiffResult {
        compare(leftRoot: leftRoot, rightRoot: rightRoot, options: options, isDataless: CloudItemStatus.isDataless(path:))
    }

    /// `isDataless` is injectable because `SF_DATALESS` cannot be set on test fixtures.
    static func compare(
        leftRoot: URL,
        rightRoot: URL,
        options: RecursiveDiffOptions = RecursiveDiffOptions(),
        isDataless: (String) -> Bool
    ) -> RecursiveDiffResult {
        let deadline = Date().addingTimeInterval(options.timeoutSeconds)
        let leftScan = scanTree(
            root: leftRoot.resolvingSymlinksInPath(),
            options: options,
            deadline: deadline,
            isDataless: isDataless
        )
        let rightScan = scanTree(
            root: rightRoot.resolvingSymlinksInPath(),
            options: options,
            deadline: deadline,
            isDataless: isDataless
        )
        let truncated = leftScan.hitTimeout || rightScan.hitTimeout || leftScan.hitMaxEntries || rightScan.hitMaxEntries
        let truncationReason: String?
        if leftScan.hitTimeout || rightScan.hitTimeout {
            truncationReason = "timeout (\(options.timeoutSeconds)s)"
        } else if leftScan.hitMaxEntries && rightScan.hitMaxEntries {
            truncationReason = "left+right maxEntries (\(options.maxEntries))"
        } else if leftScan.hitMaxEntries {
            truncationReason = "left maxEntries (\(options.maxEntries))"
        } else if rightScan.hitMaxEntries {
            truncationReason = "right maxEntries (\(options.maxEntries))"
        } else {
            truncationReason = nil
        }

        var leftOnly: [String] = []
        var rightOnly: [String] = []
        var leftNewer: [String] = []
        var rightNewer: [String] = []
        var different: [String] = []
        var identical: [String] = []
        var hashedCount = 0
        let skippedCloudCount = leftScan.cloudOnlyPaths.union(rightScan.cloudOnlyPaths).count

        // Contents below an unread cloud folder are unknown, so the other side must not report them as one-sided.
        let unreadDirs = leftScan.cloudOnlyDirs.union(rightScan.cloudOnlyDirs)
        let allKeys = Set(leftScan.items.keys).union(rightScan.items.keys).sorted()
        for key in allKeys {
            if unreadDirs.contains(where: { $0.isEmpty || key.hasPrefix($0 + "/") }) { continue }
            switch (leftScan.items[key], rightScan.items[key]) {
            case let (l?, nil):
                leftOnly.append(l.relativePath)
            case let (nil, r?):
                rightOnly.append(r.relativePath)
            case let (l?, r?):
                if l.entry.isTraversableDirectory && r.entry.isTraversableDirectory {
                    continue
                }
                if l.entry.isTraversableDirectory != r.entry.isTraversableDirectory {
                    different.append(l.relativePath)
                    continue
                }
                let pair = DirectoryDiff.compareFiles(
                    left: l.entry,
                    right: r.entry,
                    hashFiles: options.hashFiles,
                    hashedCount: &hashedCount,
                    maxFilesToHash: options.maxFilesToHash,
                    maxHashBytes: options.maxHashBytes
                )
                switch pair.0 {
                case .identical: identical.append(l.relativePath)
                case .newerHere: leftNewer.append(l.relativePath)
                case .olderHere: rightNewer.append(l.relativePath)
                default: different.append(l.relativePath)
                }
            case (nil, nil):
                break
            }
        }

        let summary = RecursiveDiffSummary(
            leftOnly: leftOnly.sorted(),
            rightOnly: rightOnly.sorted(),
            leftNewer: leftNewer.sorted(),
            rightNewer: rightNewer.sorted(),
            different: different.sorted(),
            identical: identical.sorted(),
            truncated: truncated,
            truncationReason: truncationReason,
            skippedCloudCount: skippedCloudCount
        )
        let rolled = rollUpTopLevelBadges(
            leftTopEntries: leftScan.topEntries,
            rightTopEntries: rightScan.topEntries,
            summary: summary
        )
        return RecursiveDiffResult(
            summary: summary,
            leftTopLevelBadges: rolled.leftBadges,
            rightTopLevelBadges: rolled.rightBadges
        )
    }

    public static func rollUpTopLevelBadges(
        leftTopEntries: [FileEntry],
        rightTopEntries: [FileEntry],
        summary: RecursiveDiffSummary
    ) -> (leftBadges: [String: DiffBadge], rightBadges: [String: DiffBadge]) {
        let leftMap = Dictionary(leftTopEntries.map { (DirectoryDiff.canonicalKey($0.name), $0) }, uniquingKeysWith: { a, _ in a })
        let rightMap = Dictionary(rightTopEntries.map { (DirectoryDiff.canonicalKey($0.name), $0) }, uniquingKeysWith: { a, _ in a })

        var leftFlags: [String: (lOnly: Bool, rOnly: Bool, lNew: Bool, rNew: Bool, diff: Bool)] = [:]
        func mark(_ relPath: String, update: (inout (lOnly: Bool, rOnly: Bool, lNew: Bool, rNew: Bool, diff: Bool)) -> Void) {
            let first = relPath.split(separator: "/", maxSplits: 1).first.map(String.init) ?? relPath
            let key = DirectoryDiff.canonicalKey(first)
            var state = leftFlags[key] ?? (false, false, false, false, false)
            update(&state)
            leftFlags[key] = state
        }
        for p in summary.leftOnly { mark(p) { $0.lOnly = true } }
        for p in summary.rightOnly { mark(p) { $0.rOnly = true } }
        for p in summary.leftNewer { mark(p) { $0.lNew = true } }
        for p in summary.rightNewer { mark(p) { $0.rNew = true } }
        for p in summary.different { mark(p) { $0.diff = true } }

        var leftBadges: [String: DiffBadge] = [:]
        var rightBadges: [String: DiffBadge] = [:]
        for key in Set(leftMap.keys).union(rightMap.keys) {
            switch (leftMap[key], rightMap[key]) {
            case (_?, nil):
                leftBadges[key] = .onlyHere
            case (nil, _?):
                rightBadges[key] = .onlyHere
            case let (l?, r?):
                if l.isTraversableDirectory != r.isTraversableDirectory {
                    leftBadges[key] = .different; rightBadges[key] = .different
                    continue
                }
                guard let f = leftFlags[key] else {
                    // An unread cloud folder was never compared, so leave it unbadged rather than "identical".
                    if l.isTraversableDirectory && (l.cloudStatus == .cloudOnly || r.cloudStatus == .cloudOnly) { continue }
                    leftBadges[key] = .identical; rightBadges[key] = .identical
                    continue
                }
                let hasLeftChange = f.lOnly || f.lNew
                let hasRightChange = f.rOnly || f.rNew
                if f.diff || (hasLeftChange && hasRightChange) {
                    leftBadges[key] = .different; rightBadges[key] = .different
                } else if hasLeftChange {
                    leftBadges[key] = .newerHere; rightBadges[key] = .olderHere
                } else if hasRightChange {
                    leftBadges[key] = .olderHere; rightBadges[key] = .newerHere
                } else {
                    leftBadges[key] = .identical; rightBadges[key] = .identical
                }
            case (nil, nil):
                break
            }
        }
        return (leftBadges, rightBadges)
    }

    private struct ScanOutput {
        var items: [String: ScannedItem] = [:]
        var topEntries: [FileEntry] = []
        var cloudOnlyPaths: Set<String> = []
        var cloudOnlyDirs: Set<String> = []
        var hitMaxEntries = false
        var hitTimeout = false
    }

    private struct FileID: Hashable { let dev: Int32; let ino: UInt64 }

    private static func statFileID(path: String) -> FileID? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        return FileID(dev: st.st_dev, ino: st.st_ino)
    }

    private static func scanTree(
        root: URL,
        options: RecursiveDiffOptions,
        deadline: Date,
        isDataless: (String) -> Bool
    ) -> ScanOutput {
        let fm = FileManager.default
        var out = ScanOutput()
        if isDataless(root.path) {
            out.cloudOnlyPaths.insert("")
            out.cloudOnlyDirs.insert("")
            return out
        }
        var scannedCount = 0
        var visitedDirs = Set<FileID>()
        if let rootID = statFileID(path: root.path) { visitedDirs.insert(rootID) }
        var stack: [(dirURL: URL, relPrefix: String)] = [(root, "")]

        while let current = stack.popLast() {
            if Date() >= deadline {
                out.hitTimeout = true
                break
            }
            guard let children = try? fm.contentsOfDirectory(
                at: current.dirURL,
                includingPropertiesForKeys: Array(resourceKeys),
                options: []
            ) else { continue }

            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                if Date() >= deadline {
                    out.hitTimeout = true
                    return out
                }
                let name = child.lastPathComponent
                if options.ignoredNames.contains(name) { continue }
                if scannedCount >= options.maxEntries {
                    out.hitMaxEntries = true
                    return out
                }
                scannedCount += 1

                let vals = try? child.resourceValues(forKeys: resourceKeys)
                let isSymlink = vals?.isSymbolicLink ?? false
                let isDir = !isSymlink && (vals?.isDirectory ?? false)
                let isPkg = !isSymlink && (vals?.isPackage ?? false)
                let isCloudOnly = (!isDir && vals?.ubiquitousItemDownloadingStatus == .notDownloaded) || isDataless(child.path)
                let entry = FileEntry(
                    url: child,
                    name: name,
                    isDirectory: isDir,
                    isPackage: isPkg,
                    isSymlink: isSymlink,
                    size: isDir ? nil : vals?.fileSize.map(Int64.init),
                    modifiedAt: vals?.contentModificationDate,
                    cloudStatus: isCloudOnly ? .cloudOnly : .local
                )
                let relPath = current.relPrefix.isEmpty ? name : "\(current.relPrefix)/\(name)"
                let key = DirectoryDiff.canonicalKey(relPath)
                if current.relPrefix.isEmpty { out.topEntries.append(entry) }
                if isCloudOnly { out.cloudOnlyPaths.insert(key) }
                out.items[key] = ScannedItem(relativePath: relPath, entry: entry)

                // Never traverse symlinks or packages to avoid cycles and giant bundle trees.
                // Listing a dataless folder blocks on the file provider past the deadline, so skip it too.
                if entry.isTraversableDirectory {
                    if isCloudOnly {
                        out.cloudOnlyDirs.insert(key)
                    } else if let dirID = statFileID(path: child.path), visitedDirs.insert(dirID).inserted {
                        stack.append((child, relPath))
                    }
                }
            }
        }
        return out
    }
}
