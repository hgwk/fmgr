import Darwin
import Foundation

public enum CodeSigningStatus: String, Equatable, Sendable {
    case stableCertificate
    case adHoc
    case unknown
}

public enum CLILinkStatus: Equatable, Sendable {
    case linked
    case linkedElsewhere(target: String)
    case notLinked
    case blockedByFile
}

public enum SettingsStatusError: Error, LocalizedError, Equatable, Sendable {
    case blockedByExistingFile(String)

    public var errorDescription: String? {
        switch self {
        case let .blockedByExistingFile(path):
            return "Cannot link CLI because a regular file or folder exists at \(path)."
        }
    }
}

public enum SettingsStatus {
    public static let defaultInstallCommand = "CODESIGN_ID=\"fmgr Local\" make install"

    /// Shown when `isDirectoryOnPATH` finds nothing: apps opened from Finder or the Dock do not
    /// inherit the shell `PATH`, so a miss there does not mean the CLI is unavailable in Terminal.
    public static let shellPathHint =
        "fmgr can’t read your shell PATH from here. To check the CLI, run `fmgr --version` in Terminal. If it isn’t found, add ~/.local/bin to your PATH."

    public static func defaultCLILinkURL(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        home.appendingPathComponent(".local/bin/fmgr", isDirectory: false)
    }

    public static func classifyDesignatedRequirement(_ output: String) -> CodeSigningStatus {
        let lower = output.lowercased()
        if lower.contains("certificate leaf") {
            return .stableCertificate
        }
        if lower.contains("cdhash") {
            return .adHoc
        }
        return .unknown
    }

    public static func inspectCLILink(
        linkURL: URL,
        expectedBinaryPath: String,
        fileManager: FileManager = .default
    ) -> CLILinkStatus {
        guard let attrs = try? fileManager.attributesOfItem(atPath: linkURL.path) else {
            return .notLinked
        }
        guard (attrs[.type] as? FileAttributeType) == .typeSymbolicLink,
              let rawTarget = try? fileManager.destinationOfSymbolicLink(atPath: linkURL.path) else {
            return .blockedByFile
        }
        let resolvedURL: URL
        if rawTarget.hasPrefix("/") {
            resolvedURL = URL(fileURLWithPath: rawTarget)
        } else {
            resolvedURL = linkURL.deletingLastPathComponent().appendingPathComponent(rawTarget)
        }
        let resolvedPath = resolvedURL.standardizedFileURL.path
        let expectedPath = URL(fileURLWithPath: expectedBinaryPath).standardizedFileURL.path
        if resolvedPath == expectedPath {
            return .linked
        }
        return .linkedElsewhere(target: rawTarget)
    }

    /// Creates or atomically replaces a symlink at `linkURL` pointing to `targetBinaryPath`.
    /// Never overwrites a non-symlink file or directory.
    public static func linkCLI(
        linkURL: URL,
        targetBinaryPath: String,
        fileManager: FileManager = .default
    ) throws {
        if let attrs = try? fileManager.attributesOfItem(atPath: linkURL.path),
           (attrs[.type] as? FileAttributeType) != .typeSymbolicLink {
            throw SettingsStatusError.blockedByExistingFile(linkURL.path)
        }
        let parent = linkURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)

        let tempURL = parent.appendingPathComponent(".fmgr-link-\(UUID().uuidString)", isDirectory: false)
        try fileManager.createSymbolicLink(atPath: tempURL.path, withDestinationPath: targetBinaryPath)
        if Darwin.rename(tempURL.path, linkURL.path) != 0 {
            let code = errno
            try? fileManager.removeItem(at: tempURL)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }

    public static func isDirectoryOnPATH(
        _ directory: String,
        pathEnv: String? = ProcessInfo.processInfo.environment["PATH"],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        guard let pathEnv, !pathEnv.isEmpty else { return false }
        let target = normalizeDir(directory, home: homeDirectory)
        guard !target.isEmpty else { return false }
        return pathEnv.split(separator: ":").contains { segment in
            normalizeDir(String(segment), home: homeDirectory) == target
        }
    }

    private final class PipeBuffer: @unchecked Sendable {
        var data = Data()
    }

    /// Reads `/usr/bin/codesign -dr - <appURL>` safely with a bounded timeout.
    public static func readDesignatedRequirement(
        appURL: URL,
        timeoutSeconds: Double = 1.5
    ) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-dr", "-", appURL.path]

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let outBuf = PipeBuffer()
        let errBuf = PipeBuffer()
        let group = DispatchGroup()
        let exitSem = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exitSem.signal() }

        do {
            try process.run()
        } catch {
            return nil
        }

        // Read on a dedicated thread: callers may block every pool thread, and a queued reader would then never start.
        group.enter()
        Thread.detachNewThread {
            outBuf.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        Thread.detachNewThread {
            errBuf.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let deadline = DispatchTime.now() + timeoutSeconds
        if exitSem.wait(timeout: deadline) == .timedOut {
            process.stopAfterTimeout(exited: exitSem)
            return nil
        }
        guard group.wait(timeout: max(deadline, .now() + 0.3)) == .success else { return nil }
        let stdout = String(data: outBuf.data, encoding: .utf8) ?? ""
        let stderr = String(data: errBuf.data, encoding: .utf8) ?? ""
        let combined = [stdout, stderr]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return combined.isEmpty ? nil : combined
    }

    private static func normalizeDir(_ raw: String, home: URL) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let expanded: String
        if trimmed == "~" {
            expanded = home.path
        } else if trimmed.hasPrefix("~/") {
            expanded = home.appendingPathComponent(String(trimmed.dropFirst(2))).path
        } else {
            expanded = trimmed
        }
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }
}
