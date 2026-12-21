import Darwin
import Foundation

/// Watches a single directory descriptor via kqueue/DispatchSource and debounces change notifications.
@MainActor
public final class DirectoryWatcher {
    private var fileDescriptor: Int32 = -1
    private nonisolated(unsafe) var source: DispatchSourceFileSystemObject?
    private nonisolated(unsafe) var debounceWork: DispatchWorkItem?
    private var watchedPath: String?
    private let onChange: @MainActor () -> Void

    public init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    deinit {
        source?.cancel()
        debounceWork?.cancel()
    }

    public func watch(path: String) {
        let normalized = DirectoryHistory.normalize(path)
        let targetPath = DirectoryHistory.normalize(URL(fileURLWithPath: normalized).resolvingSymlinksInPath().path)
        if watchedPath == targetPath && source != nil {
            return
        }
        stop()

        let fd = open(targetPath, O_EVTONLY)
        guard fd >= 0 else {
            return
        }

        fileDescriptor = fd
        watchedPath = targetPath
        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend, .attrib, .link],
            queue: .main
        )
        dispatchSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.scheduleNotification()
            }
        }
        dispatchSource.setCancelHandler {
            close(fd)
        }
        source = dispatchSource
        dispatchSource.resume()
    }

    public func stop() {
        debounceWork?.cancel()
        debounceWork = nil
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
                self?.onChange()
            }
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
}
