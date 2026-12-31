import Foundation
import os

/// Sizes many folders on a few dedicated threads; the owner collects finished results by calling `drain()`.
/// Dedicated threads keep long disk walks out of the shared pools that other file work needs.
public final class FolderSizeBatch: Sendable {
    public static let maxConcurrent = 3

    public struct Progress: Sendable {
        /// Folders finished since the previous `drain()`; `nil` when a folder could not be sized.
        public let results: [String: FolderSizeResult?]
        public let completed: Int
        public let total: Int
        public var isFinished: Bool { completed == total }
    }

    private struct State {
        var next = 0
        var completed = 0
        var fresh: [String: FolderSizeResult?] = [:]
        var isCancelled = false
    }

    public typealias Measure = @Sendable (_ path: String, _ isCancelled: @Sendable () -> Bool) -> FolderSizeResult?

    private let paths: [String]
    private let measure: Measure
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init(paths: [String], measure: @escaping Measure = FolderSizeBatch.measureLocalFolder) {
        self.paths = paths
        self.measure = measure
    }

    public var isCancelled: Bool { state.withLock { $0.isCancelled } }

    public func start() {
        for _ in 0..<min(Self.maxConcurrent, paths.count) {
            let thread = Thread { [self] in work() }
            thread.name = "fmgr.folder-size"
            thread.qualityOfService = .utility
            thread.start()
        }
    }

    /// Running walks stop at their next check, and nothing they find afterwards is reported.
    public func cancel() {
        state.withLock {
            $0.isCancelled = true
            $0.fresh.removeAll()
        }
    }

    public func drain() -> Progress {
        state.withLock { state in
            defer { state.fresh.removeAll() }
            return Progress(results: state.fresh, completed: state.completed, total: paths.count)
        }
    }

    /// Links are not followed and cloud-only folders are not opened, because listing one would download it.
    public static let measureLocalFolder: Measure = { path, isCancelled in
        let url = URL(fileURLWithPath: path)
        guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true,
              !CloudItemStatus.isDataless(path: path) else { return nil }
        return FolderSizeCalculator.calculate(url: url, isCancelled: isCancelled)
    }

    private func work() {
        while let path = nextPath() {
            let result = autoreleasepool { measure(path) { self.isCancelled } }
            state.withLock {
                guard !$0.isCancelled else { return }
                $0.fresh[path] = .some(result)
                $0.completed += 1
            }
        }
    }

    private func nextPath() -> String? {
        state.withLock { state in
            guard !state.isCancelled, state.next < paths.count else { return nil }
            defer { state.next += 1 }
            return paths[state.next]
        }
    }
}
