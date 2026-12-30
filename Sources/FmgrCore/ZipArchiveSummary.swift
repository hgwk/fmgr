import Darwin
import Foundation

/// Bounded, read-only `.zip` archive listing summary powered by `/usr/bin/bsdtar -tf` (UTF-8 safe).
public struct ZipArchiveSummary: Equatable, Sendable {
    public let fileCount: Int
    public let folderCount: Int
    public let topEntries: [String]
    public let remainingCount: Int
    public let truncated: Bool

    public init(
        fileCount: Int,
        folderCount: Int,
        topEntries: [String],
        remainingCount: Int = 0,
        truncated: Bool = false
    ) {
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.topEntries = topEntries
        self.remainingCount = remainingCount
        self.truncated = truncated
    }

    public var formattedSummary: String {
        if fileCount == 0 && folderCount == 0 {
            return truncated ? "Empty archive (truncated)" : "Empty archive"
        }
        var parts: [String] = []
        if fileCount > 0 {
            parts.append("\(fileCount) \(fileCount == 1 ? "file" : "files")")
        }
        if folderCount > 0 {
            parts.append("\(folderCount) \(folderCount == 1 ? "folder" : "folders")")
        }
        let base = parts.joined(separator: " · ")
        return truncated ? "\(base) (truncated)" : base
    }

    public var formattedContents: String {
        guard !topEntries.isEmpty else { return "" }
        var lines = topEntries
        if remainingCount > 0 {
            lines.append("… (+\(remainingCount) more)")
        } else if truncated {
            lines.append("… (truncated)")
        }
        return lines.joined(separator: "\n")
    }

    public static func load(
        for url: URL,
        timeoutSeconds: TimeInterval = 1.5,
        maxBytes: Int = 256 * 1024,
        maxScannedLines: Int = 1_000,
        maxTopEntries: Int = 8
    ) -> ZipArchiveSummary? {
        guard url.pathExtension.lowercased() == "zip" else { return nil }
        let resolved = url.resolvingSymlinksInPath()
        let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey])
        guard values?.isRegularFile == true,
              values?.ubiquitousItemDownloadingStatus != .notDownloaded,
              !CloudItemStatus.isDataless(path: resolved.path) else {
            return nil
        }

        let (data, hitByteCap) = readArchiveListing(
            archive: resolved,
            timeoutSeconds: timeoutSeconds,
            maxBytes: maxBytes
        )
        guard let data else { return nil }

        var raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        if hitByteCap, let lastNewline = raw.lastIndex(of: "\n") {
            raw = String(raw[..<lastNewline])
        }
        return parseListing(
            raw,
            maxScannedLines: maxScannedLines,
            maxTopEntries: maxTopEntries,
            forceTruncated: hitByteCap
        )
    }

    public static func parseListing(
        _ listing: String,
        maxScannedLines: Int = 1_000,
        maxTopEntries: Int = 8,
        forceTruncated: Bool = false
    ) -> ZipArchiveSummary {
        let lineCap = max(1, maxScannedLines)
        let entryCap = max(1, maxTopEntries)
        var seen = Set<String>()
        var fileCount = 0
        var folderCount = 0
        var topEntries: [String] = []
        var truncated = forceTruncated
        var scanned = 0

        for rawLine in listing.split(whereSeparator: \.isNewline) {
            var entry = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !entry.isEmpty else { continue }
            if entry.hasPrefix("./") {
                entry = String(entry.dropFirst(2))
            }
            guard !entry.isEmpty, !isMetadataNoise(entry) else { continue }
            let normalized = entry.precomposedStringWithCanonicalMapping
            guard seen.insert(normalized).inserted else { continue }

            if scanned >= lineCap {
                truncated = true
                break
            }
            scanned += 1

            if normalized.hasSuffix("/") {
                folderCount += 1
            } else {
                fileCount += 1
            }
            if topEntries.count < entryCap {
                topEntries.append(normalized)
            }
        }

        let totalKept = fileCount + folderCount
        let remaining = max(0, totalKept - topEntries.count)
        return ZipArchiveSummary(
            fileCount: fileCount,
            folderCount: folderCount,
            topEntries: topEntries,
            remainingCount: remaining,
            truncated: truncated
        )
    }

    private static func isMetadataNoise(_ entry: String) -> Bool {
        if entry == "__MACOSX" || entry == "__MACOSX/" || entry.hasPrefix("__MACOSX/") {
            return true
        }
        let trimmed = entry.hasSuffix("/") ? String(entry.dropLast()) : entry
        let leaf = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        return leaf == ".DS_Store"
    }

    private final class BoundedBuffer: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var truncated = false
        private let limit: Int

        init(limit: Int) { self.limit = limit }

        func append(_ chunk: Data) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if data.count + chunk.count > limit {
                let remaining = max(0, limit - data.count)
                if remaining > 0 { data.append(chunk.prefix(remaining)) }
                truncated = true
                return false
            }
            data.append(chunk)
            return true
        }

        func snapshot() -> (Data, Bool) {
            lock.lock()
            defer { lock.unlock() }
            return (data, truncated)
        }
    }

    private static func readArchiveListing(
        archive: URL,
        timeoutSeconds: TimeInterval,
        maxBytes: Int
    ) -> (Data?, Bool) {
        let process = Process()
        // Use macOS bsdtar (libarchive) instead of Info-ZIP zipinfo so UTF-8/Korean filenames never mojibake.
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.arguments = ["-tf", archive.path]

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let outBuf = BoundedBuffer(limit: maxBytes)
        let group = DispatchGroup()
        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSem.signal() }

        do { try process.run() } catch { return (nil, false) }

        // Read on a dedicated thread: callers may block every pool thread, and a queued reader would then never start.
        group.enter()
        Thread.detachNewThread {
            let handle = outPipe.fileHandleForReading
            while true {
                let chunk = handle.readData(ofLength: 8192)
                if chunk.isEmpty { break }
                if !outBuf.append(chunk) {
                    process.terminate()
                    break
                }
            }
            group.leave()
        }
        group.enter()
        Thread.detachNewThread {
            _ = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let deadline = DispatchTime.now() + timeoutSeconds
        if exitSem.wait(timeout: deadline) == .timedOut {
            process.stopAfterTimeout(exited: exitSem)
            return (nil, false)
        }
        guard group.wait(timeout: max(deadline, .now() + 0.3)) == .success else { return (nil, false) }
        let (data, hitCap) = outBuf.snapshot()
        guard hitCap || process.terminationStatus == 0 else { return (nil, false) }
        return (data, hitCap)
    }
}

extension Process {
    /// Stops a process that overran its timeout: SIGTERM, up to 200 ms to exit, then SIGKILL.
    /// `exited` must be signalled by the process's `terminationHandler`.
    func stopAfterTimeout(exited: DispatchSemaphore) {
        terminate()
        guard exited.wait(timeout: .now() + 0.2) == .timedOut, isRunning else { return }
        kill(processIdentifier, SIGKILL)
        _ = exited.wait(timeout: .now() + 0.5)
    }
}
