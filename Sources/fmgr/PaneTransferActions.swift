import AppKit
import FmgrCore
import os

enum FileTransferKind: Sendable {
    case copy(to: URL)
    case move(to: URL)
    case trash

    var progressVerb: String {
        switch self {
        case .copy: return "Copying"
        case .move: return "Moving"
        case .trash: return "Trashing"
        }
    }

    var doneVerb: String {
        switch self {
        case .copy: return "Copied"
        case .move: return "Moved"
        case .trash: return "Trashed"
        }
    }

    var failureTitle: String {
        switch self {
        case .copy: return "Copy Failed"
        case .move: return "Move Failed"
        case .trash: return "Move to Trash Failed"
        }
    }

    /// Copying the same source twice is valid; moving or trashing it twice is not.
    var consumesSources: Bool {
        if case .copy = self { return false }
        return true
    }

    func run(_ sources: [URL], isCancelled: @Sendable () -> Bool, progress: @escaping FileTransferRunner.Progress) -> TransferOutcome {
        switch self {
        case let .copy(destination):
            return FileTransferRunner.copyItems(sources, toDirectory: destination, isCancelled: isCancelled, progress: progress)
        case let .move(destination):
            return FileTransferRunner.moveItems(sources, toDirectory: destination, isCancelled: isCancelled, progress: progress)
        case .trash:
            return FileTransferRunner.trashItems(sources, isCancelled: isCancelled, progress: progress)
        }
    }

    func undoAction(for outcome: TransferOutcome) -> FileUndoAction? {
        switch self {
        case .copy: return outcome.urls.isEmpty ? nil : .create(kind: .copy, items: outcome.urls)
        case .move: return outcome.moveRecords.isEmpty ? nil : .move(items: outcome.moveRecords)
        case .trash: return outcome.moveRecords.isEmpty ? nil : .trash(items: outcome.moveRecords)
        }
    }
}

struct FileTransferResult {
    let kind: FileTransferKind
    let total: Int
    let outcome: TransferOutcome

    var statusText: String {
        let done = outcome.urls.count
        if outcome.wasCancelled { return "Stopped after \(done) of \(total)" }
        return "\(kind.doneVerb) \(done) \(done == 1 ? "item" : "items")"
    }

    /// Completed count plus the first error, or nil when nothing failed.
    var failureText: String? {
        guard let first = outcome.failures.first else { return nil }
        if total == 1 { return first.message }
        let stopped = outcome.wasCancelled ? " Stopped before the remaining items." : ""
        return "\(kind.doneVerb) \(outcome.urls.count) of \(total) items, \(outcome.failures.count) failed.\(stopped)\n\n\(first.url.lastPathComponent): \(first.message)"
    }

    /// Returns false when nothing failed. Works without a pane, so errors still show after its window closes.
    @MainActor
    @discardableResult
    func presentFailure() -> Bool {
        guard let failureText else { return false }
        FileActionPrompts.showError(title: kind.failureTitle, message: failureText)
        return true
    }
}

/// App-wide owner of background file transfers, used by every window and by the quit guard.
@MainActor
final class FileTransferCenter {
    static let shared = FileTransferCenter()

    private struct ActiveTransfer {
        let consumedPaths: Set<String>
        let cancelFlag: OSAllocatedUnfairLock<Bool>
    }

    private var active: [UUID: ActiveTransfer] = [:]
    var onIdle: (() -> Void)?

    var activeCount: Int { active.count }

    /// Stops every active transfer after the item it is currently processing.
    func cancelActiveTransfer() {
        for transfer in active.values { transfer.cancelFlag.withLock { $0 = true } }
    }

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
        let cancelFlag = OSAllocatedUnfairLock(initialState: false)
        active[id] = ActiveTransfer(
            consumedPaths: kind.consumesSources ? Set(pending.map(\.path)) : [],
            cancelFlag: cancelFlag
        )
        let total = pending.count
        onProgress("\(kind.progressVerb) \(total) \(total == 1 ? "item" : "items")…")

        let lastReport = OSAllocatedUnfairLock(initialState: DispatchTime.now().uptimeNanoseconds)
        Task.detached(priority: .userInitiated) {
            let outcome = kind.run(pending, isCancelled: { cancelFlag.withLock { $0 } }) { completed, total, _ in
                let now = DispatchTime.now().uptimeNanoseconds
                let isDue = lastReport.withLock { last in
                    guard now - last >= 100_000_000 else { return false }
                    last = now
                    return true
                }
                guard isDue else { return }
                Self.deliverOnMain { onProgress("\(kind.progressVerb) \(completed + 1) of \(total)…") }
            }
            Self.deliverOnMain {
                // Undo is recorded before the transfer stops counting as active, so quitting cannot lose it.
                if let action = kind.undoAction(for: outcome) { onRecordUndo(action) }
                self.active[id] = nil
                onFinish(FileTransferResult(kind: kind, total: total, outcome: outcome))
                if self.active.isEmpty { self.onIdle?() }
            }
        }
    }

    /// Uses the run loop, not the main queue: `.terminateLater` can spin a nested run loop inside a main-queue block,
    /// where queued main-actor work would never run and quitting would hang.
    private nonisolated static func deliverOnMain(_ body: @escaping @MainActor @Sendable () -> Void) {
        RunLoop.main.perform(inModes: [.common, .modalPanel]) {
            MainActor.assumeIsolated { body() }
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }
}

extension PaneViewController {
    func showTransferResult(_ result: FileTransferResult) {
        if result.presentFailure() { return }
        let message = result.statusText
        showTransientStatus(message)
        // The folder reload that follows a transfer rewrites the status bar, so show the result again after it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated { self?.showTransientStatus(message) }
        }
    }

    func trashSelected() {
        let urls = selectedEntries().map(\.url)
        guard !urls.isEmpty else { return }
        FileTransferCenter.shared.start(
            .trash,
            sources: urls,
            onRecordUndo: { [weak self] action in self?.onRecordUndo?(action) },
            onProgress: { [weak self] message in self?.showTransientStatus(message, autoClear: false) },
            onFinish: { [weak self] result in
                guard let self else { result.presentFailure(); return }
                let trashed = Set(result.outcome.urls.map { DirectoryHistory.normalize($0.path) })
                if let selected = self.session.activeTab(in: self.side)?.selectedPath, trashed.contains(selected) {
                    self.session.setSelectedPath(nil, in: self.side)
                }
                self.reloadCurrentDirectory(force: true)
                self.showTransferResult(result)
            }
        )
    }
}

extension DualPaneViewController {
    func copyToOtherPane(urls: [URL], from source: PaneSide? = nil) {
        transferToOtherPane(urls: urls, from: source, move: false)
    }

    func moveToOtherPane(urls: [URL], from source: PaneSide? = nil) {
        transferToOtherPane(urls: urls, from: source, move: true)
    }

    private func transferToOtherPane(urls: [URL], from source: PaneSide?, move: Bool) {
        guard !urls.isEmpty else { return }
        let fromSide = source ?? session.activePaneSide
        let targetSide = fromSide.other
        if !session.activeWorkspace.splitEnabled {
            session.setSplitEnabled(true)
        }
        // Captured once: navigating during the transfer must not change where files land.
        guard let destPath = session.activeTab(in: targetSide)?.currentPath else { return }
        let normalizedDest = DirectoryHistory.normalize(destPath)
        let eligible = move
            ? urls.filter { DirectoryHistory.normalize($0.deletingLastPathComponent().path) != normalizedDest }
            : urls
        let sourcePane = paneVC(for: fromSide)
        guard !eligible.isEmpty else {
            sourcePane.showTransientStatus("Already in target folder")
            return
        }
        let destination = URL(fileURLWithPath: destPath)
        FileTransferCenter.shared.start(
            move ? .move(to: destination) : .copy(to: destination),
            sources: eligible,
            onRecordUndo: { [weak self] action in self?.onRecordUndo?(action) },
            onProgress: { [weak sourcePane] message in sourcePane?.showTransientStatus(message, autoClear: false) },
            onFinish: { [weak self] result in
                guard let self else { result.presentFailure(); return }
                if let first = result.outcome.urls.first,
                   self.session.activeTab(in: targetSide)?.currentPath == destPath {
                    self.session.setSelectedPath(first.path, in: targetSide)
                }
                self.reloadAllVisiblePanes()
                self.paneVC(for: fromSide).showTransferResult(result)
            }
        )
    }
}
