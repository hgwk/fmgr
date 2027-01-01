import Darwin
import Foundation

/// Watches one folder and debounces change notifications, but never holds one back longer than `maxWait`.
/// Its descriptor (kqueue) reports added, removed and renamed items at once; `DirectChildEventStream` adds changes
/// inside the folder's direct children.
/// When the folder itself is deleted or renamed, briefly retries the same path so a recreated folder stays watched.
@MainActor
public final class DirectoryWatcher {
    private var fileDescriptor: Int32 = -1
    private nonisolated(unsafe) var source: DispatchSourceFileSystemObject?
    private nonisolated(unsafe) var debounceWork: DispatchWorkItem?
    private nonisolated(unsafe) var rearmWork: DispatchWorkItem?
    private var childEvents: DirectChildEventStream?
    /// Changes with every arm and stop, so events already on their way from an older stream are ignored.
    private var armGeneration = 0
    private var firstPendingAt: DispatchTime?
    private var watchedPath: String?
    private static let debounce: TimeInterval = 0.12
    private static let maxWait: TimeInterval = 0.5
    private static let rearmDelays: [TimeInterval] = [0.05, 0.1, 0.2, 0.4, 0.8, 1.6, 3.2]
    private let onChange: @MainActor () -> Void

    public init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    deinit {
        source?.cancel()
        debounceWork?.cancel()
        rearmWork?.cancel()
    }

    public func watch(path: String) {
        let normalized = DirectoryHistory.normalize(path)
        let targetPath = DirectoryHistory.normalize(URL(fileURLWithPath: normalized).resolvingSymlinksInPath().path)
        if watchedPath == targetPath && (source != nil || rearmWork != nil) {
            return
        }
        stop()
        _ = arm(targetPath)
    }

    private func arm(_ targetPath: String) -> Bool {
        let fd = open(targetPath, O_EVTONLY)
        guard fd >= 0 else { return false }

        fileDescriptor = fd
        watchedPath = targetPath
        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend, .attrib, .link],
            queue: .main
        )
        dispatchSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.handleEvent()
            }
        }
        dispatchSource.setCancelHandler {
            close(fd)
        }
        source = dispatchSource
        dispatchSource.resume()
        watchChildren(of: fd)
        return true
    }

    private func watchChildren(of descriptor: Int32) {
        armGeneration += 1
        let generation = armGeneration
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) == 0 else { return }
        let realPath = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        childEvents = DirectChildEventStream(folder: realPath) { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.armGeneration == generation else { return }
                    self.scheduleNotification()
                }
            }
        }
    }

    private func stopWatchingChildren() {
        armGeneration += 1
        childEvents = nil
    }

    private func handleEvent() {
        guard let activeSource = source else { return }
        let events = activeSource.data
        scheduleNotification()
        guard !events.isDisjoint(with: [.delete, .rename]) else { return }
        // The descriptor follows the old inode, so drop it and reopen whatever now lives at the path.
        source = nil
        fileDescriptor = -1
        activeSource.cancel()
        stopWatchingChildren()
        scheduleRearm(attempt: 0)
    }

    private func scheduleRearm(attempt: Int) {
        rearmWork = nil
        guard let path = watchedPath, Self.rearmDelays.indices.contains(attempt) else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.arm(path) {
                    self.rearmWork = nil
                    self.scheduleNotification()
                } else {
                    self.scheduleRearm(attempt: attempt + 1)
                }
            }
        }
        rearmWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rearmDelays[attempt], execute: work)
    }

    public func stop() {
        debounceWork?.cancel()
        debounceWork = nil
        firstPendingAt = nil
        stopWatchingChildren()
        rearmWork?.cancel()
        rearmWork = nil
        watchedPath = nil
        if let activeSource = source {
            source = nil
            fileDescriptor = -1
            activeSource.cancel()
        } else if fileDescriptor >= 0 {
            close(fileDescriptor)
            fileDescriptor = -1
        }
    }

    private func scheduleNotification() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.debounceWork = nil
                self.firstPendingAt = nil
                self.onChange()
            }
        }
        debounceWork = work
        let now = DispatchTime.now()
        let first = firstPendingAt ?? now
        firstPendingAt = first
        DispatchQueue.main.asyncAfter(deadline: min(now + Self.debounce, first + Self.maxWait), execute: work)
    }
}
