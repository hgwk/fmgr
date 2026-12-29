import Darwin
import Foundation

/// Git details for the Inspector. Merely selecting an item may only call `readBranchOnly`: `git status`
/// can run commands named in the repository's own config (such as `filter.<name>.clean`).
public enum GitRepoInspector {
    private static let maxPointerBytes = 1024
    private static let maxStatusBytes = 8 * 1024 * 1024

    /// Reads `.git/HEAD` directly, without starting any process or reading the repository config.
    public static func readBranchOnly(for url: URL) -> String? {
        guard let root = findGitRoot(for: url.resolvingSymlinksInPath()),
              let gitDirectory = gitDirectory(forRoot: root),
              let head = readPointerFile(gitDirectory.appendingPathComponent("HEAD")) else { return nil }
        return parseHead(head)
    }

    /// Runs `git status`. Call only on an explicit user action: hooks and fsmonitor are disabled, but a
    /// content filter configured by the repository can still run. Blocks for up to about `timeoutSeconds`.
    public static func loadStatus(for url: URL, timeoutSeconds: TimeInterval = 2.0) -> String? {
        let resolved = url.resolvingSymlinksInPath()
        guard let root = findGitRoot(for: resolved),
              let output = runStatus(root: root, timeoutSeconds: timeoutSeconds) else { return nil }
        return parseStatusPorcelain(output)
    }

    public static func findGitRoot(for url: URL, fileManager: FileManager = .default) -> URL? {
        var isDir: ObjCBool = false
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDir)
        var cursor = (exists && isDir.boolValue ? url : url.deletingLastPathComponent()).standardizedFileURL
        while true {
            if fileManager.fileExists(atPath: cursor.appendingPathComponent(".git").path) {
                return cursor
            }
            if cursor.path == "/" || cursor.path.isEmpty { return nil }
            let parent = cursor.deletingLastPathComponent().standardizedFileURL
            if parent.path == cursor.path { return nil }
            cursor = parent
        }
    }

    static func parseHead(_ text: String) -> String? {
        guard let line = text.split(whereSeparator: \.isNewline).first else { return nil }
        let head = line.trimmingCharacters(in: .whitespaces)
        let branchPrefix = "ref: refs/heads/"
        if head.hasPrefix(branchPrefix) {
            let branch = String(head.dropFirst(branchPrefix.count))
            // Reftable repositories keep the real branch elsewhere and store this placeholder in HEAD.
            return branch.isEmpty || branch == ".invalid" ? nil : branch
        }
        guard head.count == 40 || head.count == 64, head.allSatisfy(\.isHexDigit) else { return nil }
        return "detached @ \(head.prefix(7))"
    }

    static func parseStatusPorcelain(_ output: String) -> String? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard let first = lines.first, first.hasPrefix("## ") else { return nil }
        let header = String(first.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        let branch: String
        if header.hasPrefix("HEAD (no branch)") {
            branch = "detached"
        } else if header.hasPrefix("No commits yet on ") {
            branch = String(header.dropFirst("No commits yet on ".count)).components(separatedBy: "...").first ?? "main"
        } else {
            let beforeDots = header.components(separatedBy: "...").first ?? header
            branch = beforeDots.components(separatedBy: " ").first ?? beforeDots
        }
        let changed = lines.dropFirst().filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        return changed == 0 ? "\(branch) · clean" : "\(branch) · \(changed) changed"
    }

    /// `.git` is a directory, or in worktrees and submodules a file holding `gitdir: <path>`.
    private static func gitDirectory(forRoot root: URL) -> URL? {
        let dotGit = root.appendingPathComponent(".git")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dotGit.path, isDirectory: &isDir) else { return nil }
        if isDir.boolValue { return dotGit }
        guard let line = readPointerFile(dotGit)?.split(whereSeparator: \.isNewline).first,
              line.hasPrefix("gitdir:") else { return nil }
        let target = line.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty else { return nil }
        return target.hasPrefix("/")
            ? URL(fileURLWithPath: target, isDirectory: true)
            : root.appendingPathComponent(target, isDirectory: true).standardizedFileURL
    }

    /// Reads at most 1 KB of a local regular file; `O_NONBLOCK` keeps a planted FIFO from blocking.
    private static func readPointerFile(_ url: URL) -> String? {
        guard !CloudItemStatus.isDataless(path: url.path) else { return nil }
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        var bytes = [UInt8](repeating: 0, count: maxPointerBytes)
        let count = read(fd, &bytes, maxPointerBytes)
        guard count > 0 else { return nil }
        return String(decoding: bytes[0..<count], as: UTF8.self)
    }

    private static func runStatus(root: URL, timeoutSeconds: TimeInterval) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = [
            "--no-optional-locks",
            "-c", "core.fsmonitor=false",
            "-c", "core.untrackedCache=false",
            "-c", "core.hooksPath=/dev/null",
            "-C", root.path,
            "status", "--porcelain=v1", "-b", "--untracked-files=normal",
        ]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        do { try process.run() } catch { return nil }

        let output = StatusOutput(limit: maxStatusBytes)
        let drained = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            let handle = outPipe.fileHandleForReading
            while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty { output.append(chunk) }
            drained.signal()
        }

        guard exited.wait(timeout: .now() + timeoutSeconds) == .success else {
            process.terminate()
            if exited.wait(timeout: .now() + 0.3) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 0.5)
            }
            return nil
        }
        guard drained.wait(timeout: .now() + 0.5) == .success,
              process.terminationStatus == 0,
              let data = output.complete() else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Keeps output up to `limit`; beyond it the reader still drains the pipe but the result is discarded.
    private final class StatusOutput: @unchecked Sendable {
        private let lock = NSLock()
        private let limit: Int
        private var data = Data()
        private var overflowed = false

        init(limit: Int) { self.limit = limit }

        func append(_ chunk: Data) {
            lock.lock(); defer { lock.unlock() }
            if data.count + chunk.count > limit { overflowed = true } else { data.append(chunk) }
        }

        func complete() -> Data? {
            lock.lock(); defer { lock.unlock() }
            return overflowed ? nil : data
        }
    }
}
