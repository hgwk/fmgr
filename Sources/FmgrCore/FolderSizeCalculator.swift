import Foundation

public struct FolderSizeResult: Sendable, Equatable {
    public let bytes: Int64
    public let fileCount: Int
    public let folderCount: Int
    public let skippedCloudCount: Int
    public let truncated: Bool
    public let truncationReason: String?
    /// Items that could not be opened, usually for lack of permission.
    public let unreadableCount: Int

    public init(
        bytes: Int64,
        fileCount: Int,
        folderCount: Int,
        skippedCloudCount: Int,
        truncated: Bool,
        truncationReason: String?,
        unreadableCount: Int = 0
    ) {
        self.bytes = bytes
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.skippedCloudCount = skippedCloudCount
        self.truncated = truncated
        self.truncationReason = truncationReason
        self.unreadableCount = unreadableCount
    }

    /// True when `bytes` is only a lower bound.
    public var isPartial: Bool { truncated || skippedCloudCount > 0 || unreadableCount > 0 }

    /// Text for the List View Size column.
    public var columnText: String { isPartial ? "≥ \(formattedSize)" : formattedSize }

    public var formattedSize: String {
        if bytes <= 0 { return "0 bytes" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    public var formattedSummary: String {
        let sizePart = truncated ? "≥ \(formattedSize)" : formattedSize
        let countPart: String
        if truncated {
            let entryCount = fileCount + folderCount
            countPart = "\(Self.formatInt(entryCount))+ entries"
        } else {
            countPart = "\(Self.formatInt(fileCount)) \(fileCount == 1 ? "file" : "files")"
        }
        let cloudPart = skippedCloudCount > 0 ? " (\(Self.formatInt(skippedCloudCount)) cloud)" : ""
        return "\(sizePart) · \(countPart)\(cloudPart)"
    }

    public var detailNote: String? {
        var notes: [String] = []
        if truncated, let reason = truncationReason {
            notes.append("Stopped at \(reason)")
        }
        if skippedCloudCount > 0 {
            notes.append("\(Self.formatInt(skippedCloudCount)) cloud-only skipped")
        }
        if unreadableCount > 0 {
            notes.append("\(Self.formatInt(unreadableCount)) could not be read")
        }
        return notes.isEmpty ? nil : notes.joined(separator: " · ")
    }

    public var tooltipText: String {
        var lines: [String] = [
            "\(Self.formatInt64(bytes)) bytes",
            "\(Self.formatInt(fileCount)) \(fileCount == 1 ? "file" : "files"), \(Self.formatInt(folderCount)) \(folderCount == 1 ? "folder" : "folders")",
        ]
        if let note = detailNote {
            lines.append(note)
        }
        return lines.joined(separator: "\n")
    }

    private static func formatInt(_ value: Int) -> String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        return fmt.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static func formatInt64(_ value: Int64) -> String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        return fmt.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

/// Bounded, symlink-safe, cloud-safe recursive byte tally for on-demand folder sizing.
public enum FolderSizeCalculator {
    private static let resourceKeys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .fileSizeKey,
        .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
    ]

    public static func calculate(
        url: URL,
        maxEntries: Int = 25_000,
        timeoutSeconds: TimeInterval = 2.5,
        isCancelled: @Sendable () -> Bool = { false }
    ) -> FolderSizeResult? {
        calculate(
            url: url,
            maxEntries: maxEntries,
            timeoutSeconds: timeoutSeconds,
            isDataless: CloudItemStatus.isDataless(path:),
            isCancelled: isCancelled
        )
    }

    /// `isDataless` is injectable because `SF_DATALESS` cannot be set on test fixtures.
    static func calculate(
        url: URL,
        maxEntries: Int = 25_000,
        timeoutSeconds: TimeInterval = 2.5,
        isDataless: (String) -> Bool,
        isCancelled: @Sendable () -> Bool = { false }
    ) -> FolderSizeResult? {
        guard !isCancelled() else { return nil }
        let rootURL = url.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir),
              isDir.boolValue,
              FileManager.default.isReadableFile(atPath: rootURL.path) else {
            return nil
        }

        // Listing a dataless folder blocks on the file provider, so never enumerate one.
        if isDataless(rootURL.path) {
            return FolderSizeResult(bytes: 0, fileCount: 0, folderCount: 0, skippedCloudCount: 1, truncated: false, truncationReason: nil)
        }

        let keys = Array(resourceKeys)
        var unreadableCount = 0
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in unreadableCount += 1; return true }
        ) else {
            return nil
        }

        let deadline = Date().addingTimeInterval(max(0.05, timeoutSeconds))
        var totalBytes: Int64 = 0
        var fileCount = 0
        var folderCount = 0
        var skippedCloudCount = 0
        var scannedCount = 0
        var truncated = false
        var truncationReason: String?

        while let next = enumerator.nextObject() as? URL {
            if (scannedCount & 63) == 0 {
                if isCancelled() { return nil }
                if Date() >= deadline {
                    truncated = true
                    truncationReason = "timeout (\(timeoutSeconds)s)"
                    break
                }
            }

            scannedCount += 1
            if scannedCount > maxEntries {
                truncated = true
                truncationReason = "maxEntries (\(maxEntries))"
                break
            }

            let values = try? next.resourceValues(forKeys: resourceKeys)
            if values?.isSymbolicLink == true {
                enumerator.skipDescendants()
                continue
            }

            if values?.isDirectory == true {
                if isDataless(next.path) {
                    enumerator.skipDescendants()
                    skippedCloudCount += 1
                    continue
                }
                folderCount += 1
                continue
            }

            guard values?.isRegularFile == true else { continue }

            let dlStatus = values?.ubiquitousItemDownloadingStatus
            let isUbiquitous = values?.isUbiquitousItem == true
            let isCloudOnly = (isUbiquitous && dlStatus != .current && dlStatus != .downloaded)
                || isDataless(next.path)
            if CloudItemStatus.detect(downloadingStatus: dlStatus, isDownloading: false, isDataless: isCloudOnly) == .cloudOnly {
                skippedCloudCount += 1
                continue
            }

            totalBytes += Int64(values?.fileSize ?? 0)
            fileCount += 1
        }

        guard !isCancelled() else { return nil }
        return FolderSizeResult(
            bytes: totalBytes,
            fileCount: fileCount,
            folderCount: folderCount,
            skippedCloudCount: skippedCloudCount,
            truncated: truncated,
            truncationReason: truncationReason,
            unreadableCount: unreadableCount
        )
    }
}
