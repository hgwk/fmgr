import Foundation

/// Runs `/usr/bin/bsdtar` with bounded output, a time limit, and an optional stop check.
/// Pipes are read on their own threads: callers may block every pool thread, and a queued reader would then never start.
enum ArchiveToolRunner {
    enum Ending: Equatable, Sendable {
        case exited(Int32)
        case timedOut
        /// Output went past `maxOutputBytes`.
        case overflowed
        /// `shouldStop` returned true.
        case stopped
    }

    struct Result: Sendable {
        let ending: Ending
        let output: Data
        let errorText: String
    }

    static func run(
        _ arguments: [String],
        in directory: URL? = nil,
        timeoutSeconds: TimeInterval,
        maxOutputBytes: Int = 64 * 1024,
        shouldStop: (() -> Bool)? = nil
    ) throws -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        process.currentDirectoryURL = directory
        process.arguments = arguments
        // Apps launched from Finder have no locale, and bsdtar then garbles non-ASCII names.
        process.environment = ProcessInfo.processInfo.environment
            .merging(["LC_ALL": "en_US.UTF-8"]) { _, utf8 in utf8 }
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        try process.run()

        let output = CappedOutput(limit: maxOutputBytes), errors = CappedOutput(limit: 64 * 1024)
        let drained = DispatchGroup()
        for (pipe, buffer) in [(outPipe, output), (errPipe, errors)] {
            drained.enter()
            Thread.detachNewThread {
                let handle = pipe.fileHandleForReading
                while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty { buffer.append(chunk) }
                drained.leave()
            }
        }

        let deadline = DispatchTime.now() + timeoutSeconds
        var early: Ending?
        while exited.wait(timeout: min(deadline, .now() + 0.2)) == .timedOut {
            if output.isOverflowed { early = .overflowed }
            else if shouldStop?() == true { early = .stopped }
            else if DispatchTime.now() >= deadline { early = .timedOut }
            guard early != nil else { continue }
            process.stopAfterTimeout(exited: exited)
            break
        }
        let isComplete = drained.wait(timeout: .now() + 5) == .success
        let ending = early ?? (output.isOverflowed ? .overflowed : isComplete ? .exited(process.terminationStatus) : .timedOut)
        return Result(ending: ending, output: output.data, errorText: String(decoding: errors.data, as: UTF8.self))
    }

    /// Keeps output up to `limit`; the reader still drains the pipe beyond it.
    private final class CappedOutput: @unchecked Sendable {
        private let lock = NSLock()
        private let limit: Int
        private var stored = Data()
        private var overflowed = false

        init(limit: Int) { self.limit = limit }

        var data: Data { lock.withLock { stored } }
        var isOverflowed: Bool { lock.withLock { overflowed } }

        func append(_ chunk: Data) {
            lock.withLock {
                let room = limit - stored.count
                if chunk.count > room { overflowed = true }
                stored.append(chunk.prefix(max(0, room)))
            }
        }
    }
}
