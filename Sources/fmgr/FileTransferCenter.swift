import AppKit
import FmgrCore
import os

/// App-wide owner of background file transfers and other file changes, used by every window and by the quit guard.
@MainActor
final class FileTransferCenter {
    static let shared = FileTransferCenter()
    /// Posted on the main thread when a transfer starts, progresses, is asked to stop, or ends.
    static let didChange = Notification.Name("fmgr.fileTransferCenterDidChange")

    private struct ActiveTransfer {
        let consumedPaths: Set<String>
        let cancelFlag: OSAllocatedUnfairLock<Bool>
        /// False while checking for conflicts or waiting for an answer, when no file has changed yet.
        var isRunning = false
        var verb = ""
        var progress: TransferProgress?
        var startedAt = ContinuousClock.now
    }

    /// What the progress popover shows: the newest running transfer.
    struct Snapshot {
        let verb: String
        let progress: TransferProgress
        let otherCount: Int
        let isStopping: Bool
    }

    private var active: [UUID: ActiveTransfer] = [:]
    private var uncancellableCount = 0
    var onIdle: (() -> Void)?

    /// Everything that quitting must wait for, whether or not it can be stopped.
    var activeCount: Int { active.values.filter(\.isRunning).count + uncancellableCount }

    /// True only when `cancelActiveTransfer()` has something to stop.
    var canCancel: Bool { active.values.contains(where: \.isRunning) }

    /// Nil while nothing runs that can be stopped.
    var snapshot: Snapshot? {
        let running = active.values.filter(\.isRunning)
        guard let newest = running.max(by: { $0.startedAt < $1.startedAt }), let progress = newest.progress else { return nil }
        let isStopping = running.allSatisfy { $0.cancelFlag.withLock { $0 } }
        return Snapshot(verb: newest.verb, progress: progress, otherCount: running.count - 1, isStopping: isStopping)
    }

    /// Stops every active transfer: at once while bytes are copied to another volume, otherwise after the current item.
    func cancelActiveTransfer() {
        for transfer in active.values { transfer.cancelFlag.withLock { $0 = true } }
        postChange()
    }

    /// Asks about name conflicts first, then runs in the background. Cancelling the prompt changes nothing.
    /// Does nothing when every source is already being moved or trashed by another transfer.
    func start(
        _ kind: FileTransferKind,
        sources: [URL],
        onRecordUndo: @escaping @MainActor (FileUndoAction) -> Void,
        onProgress: @escaping @MainActor (String) -> Void,
        onFinish: @escaping @MainActor (FileTransferResult) -> Void
    ) {
        let claimed = active.values.reduce(into: Set<String>()) { $0.formUnion($1.consumedPaths) }
        let pending = kind.consumesSources ? sources.filter { !claimed.contains($0.path) } : sources
        guard !pending.isEmpty else { return }

        let id = UUID()
        active[id] = ActiveTransfer(
            consumedPaths: kind.consumesSources ? Set(pending.map(\.path)) : [],
            cancelFlag: OSAllocatedUnfairLock(initialState: false)
        )
        let runTransfer: @MainActor (ConflictResolution) -> Void = { resolution in
            self.run(kind, id: id, sources: pending, resolution: resolution, onRecordUndo: onRecordUndo, onProgress: onProgress, onFinish: onFinish)
        }
        guard let destination = kind.destination else {
            runTransfer(.keepBoth)
            return
        }
        Task.detached(priority: .userInitiated) {
            let plan = TransferConflictPlanner.plan(incoming: pending, destination: destination)
            // Default mode only, so the prompt never opens during a drag, another alert, or a pending quit.
            Self.deliverOnMain(inModes: [.default]) {
                guard plan.hasConflicts else {
                    runTransfer(.keepBoth)
                    return
                }
                guard let resolution = TransferConflictPrompt.ask(plan: plan, destination: destination) else {
                    self.active[id] = nil
                    return
                }
                runTransfer(resolution)
            }
        }
    }

    private func run(
        _ kind: FileTransferKind,
        id: UUID,
        sources: [URL],
        resolution: ConflictResolution,
        onRecordUndo: @escaping @MainActor (FileUndoAction) -> Void,
        onProgress: @escaping @MainActor (String) -> Void,
        onFinish: @escaping @MainActor (FileTransferResult) -> Void
    ) {
        guard let cancelFlag = active[id]?.cancelFlag else { return }
        let total = sources.count
        active[id]?.isRunning = true
        active[id]?.verb = kind.progressVerb
        active[id]?.startedAt = .now
        active[id]?.progress = TransferProgress(completed: 0, total: total, currentName: sources.first?.lastPathComponent ?? "")
        onProgress("\(kind.progressVerb) \(total) \(total == 1 ? "item" : "items")…")
        postChange()

        let lastReport = OSAllocatedUnfairLock(initialState: DispatchTime.now().uptimeNanoseconds)
        Task.detached(priority: .userInitiated) {
            let outcome = kind.run(sources, resolution: resolution, isCancelled: { cancelFlag.withLock { $0 } }) { progress in
                let now = DispatchTime.now().uptimeNanoseconds
                let isDue = lastReport.withLock { last in
                    guard now - last >= 100_000_000 else { return false }
                    last = now
                    return true
                }
                guard isDue else { return }
                Self.deliverOnMain {
                    self.active[id]?.progress = progress
                    onProgress(progress.statusText(verb: kind.progressVerb))
                    self.postChange()
                }
            }
            Self.deliverOnMain {
                // Undo is recorded before the transfer stops counting as active, so quitting cannot lose it.
                if let action = kind.undoAction(for: outcome) { onRecordUndo(action) }
                self.active[id] = nil
                self.postChange()
                onFinish(FileTransferResult(kind: kind, total: total, outcome: outcome))
                if self.activeCount == 0 { self.onIdle?() }
            }
        }
    }

    private func postChange() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// Runs file changes that have no stop point, such as undo or zip, and counts them as active until `onFinish`.
    /// `work` returns its errors, so every outcome reaches the point where the count drops.
    func runUncancellable<Value: Sendable>(
        _ work: @escaping @Sendable () -> Value,
        onFinish: @escaping @MainActor (Value) -> Void
    ) {
        uncancellableCount += 1
        Task.detached(priority: .userInitiated) {
            let value = work()
            Self.deliverOnMain {
                self.uncancellableCount -= 1
                onFinish(value)
                if self.activeCount == 0 { self.onIdle?() }
            }
        }
    }

    /// Uses the run loop, not the main queue: `.terminateLater` can spin a nested run loop inside a main-queue block,
    /// where queued main-actor work would never run and quitting would hang.
    private nonisolated static func deliverOnMain(
        inModes modes: [RunLoop.Mode] = [.common, .modalPanel],
        _ body: @escaping @MainActor @Sendable () -> Void
    ) {
        RunLoop.main.perform(inModes: modes) {
            MainActor.assumeIsolated { body() }
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }
}
