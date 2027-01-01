import CoreServices
import Foundation

/// Reports writes, tag changes and permission changes of a folder's direct children, which the folder's own
/// descriptor does not see. FSEvents always covers the whole subtree, so deeper paths are dropped on a background
/// queue before they cost anything. A file that is kept open for writing is reported only when it is closed.
final class DirectChildEventStream {
    private static let queue = DispatchQueue(label: "com.hgwk.fmgr.direct-child-events", qos: .utility)
    private static let latency: CFTimeInterval = 0.15
    private let stream: FSEventStreamRef

    /// `folder` must be the real on-disk path without symlinks. `onChange` runs on a background queue.
    init?(folder: String, onChange: @escaping @Sendable () -> Void) {
        let receiver = Receiver(filter: DirectChildEventFilter(folder: folder), onChange: onChange)
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(receiver).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                return UnsafeRawPointer(Unmanaged<Receiver>.fromOpaque(info).retain().toOpaque())
            },
            release: { info in
                if let info { Unmanaged<Receiver>.fromOpaque(info).release() }
            },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let receiver = Unmanaged<Receiver>.fromOpaque(info).takeUnretainedValue()
            let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            if (0..<count).contains(where: { receiver.filter.matches(paths[$0], flags: flags[$0]) }) { receiver.onChange() }
        }
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, [folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        ) else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, Self.queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
    }

    deinit {
        // On the callback queue, so no callback is running or can start once this returns.
        Self.queue.sync {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
        }
        FSEventStreamRelease(stream)
    }

    private final class Receiver {
        let filter: DirectChildEventFilter
        let onChange: @Sendable () -> Void

        init(filter: DirectChildEventFilter, onChange: @escaping @Sendable () -> Void) {
            self.filter = filter
            self.onChange = onChange
        }
    }
}

/// Event flags are not used to tell changes apart, because FSEvents repeats earlier flags of the same file.
struct DirectChildEventFilter {
    private let folder: String
    private let depth: Int

    init(folder: String) {
        self.folder = folder
        depth = folder == "/" ? 0 : folder.utf8.count { $0 == UInt8(ascii: "/") }
    }

    func matches(_ path: UnsafePointer<CChar>, flags: FSEventStreamEventFlags) -> Bool {
        var slashes = 0
        var cursor = path
        while cursor.pointee != 0 {
            if cursor.pointee == CChar(UInt8(ascii: "/")) { slashes += 1 }
            // Most events come from deep inside the subtree, so stop before building a string.
            if slashes > depth + 1 { return false }
            cursor += 1
        }
        // Events were dropped around here, so a direct child may have changed.
        if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0 { return true }
        guard slashes == depth + 1 else { return false }
        // `==` also matches the decomposed spelling in which FSEvents reports names.
        return (String(cString: path) as NSString).deletingLastPathComponent == folder
    }
}
