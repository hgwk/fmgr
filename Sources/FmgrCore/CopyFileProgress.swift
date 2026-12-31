import Darwin
import Foundation

/// Copies single files with `copyfile(3)` and adds up their bytes for one transferred item.
/// Used only on the thread that runs the copy.
final class CopyFileProgress {
    private static let reportInterval: UInt64 = 100_000_000

    private let total: Int64
    private let control: TransferControl
    private var finishedBytes: Int64 = 0
    private var reportedBytes: Int64 = 0
    private var lastReport: UInt64 = 0
    private var wasStopped = false

    init(total: Int64, control: TransferControl) {
        self.total = total
        self.control = control
    }

    /// Stays true once seen, so a stop cannot be missed between two checks.
    var isCancelled: Bool {
        if !wasStopped { wasStopped = control.isCancelled() }
        return wasStopped
    }

    /// Copies one file or link with its metadata. Returns 0 or an error number, `ECANCELED` after a stop.
    func copyFile(_ source: UnsafePointer<CChar>, _ destination: UnsafePointer<CChar>) -> Int32 {
        guard let state = copyfile_state_alloc() else { return ENOMEM }
        defer { copyfile_state_free(state) }
        // `copyfile` is synchronous, so the callback context only has to outlive this one call.
        return withExtendedLifetime(self) {
            copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(Self.callback, to: UnsafeRawPointer.self))
            copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), Unmanaged.passUnretained(self).toOpaque())
            let flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_NOFOLLOW | COPYFILE_EXCL)
            guard copyfile(source, destination, state, flags) == 0 else {
                let code = errno
                return wasStopped ? ECANCELED : (code == 0 ? EIO : code)
            }
            if wasStopped { return ECANCELED }
            finishedBytes += Self.copiedBytes(state)
            report(finishedBytes)
            return 0
        }
    }

    /// Compressed or changing files can differ from the scanned size, so the last report is always the total.
    func finish() {
        guard total > 0, reportedBytes < total else { return }
        control.onBytes?(total, total)
    }

    /// Must quit on errors: continuing after a failed write tries the same write again without end.
    private static let callback: copyfile_callback_t = { what, stage, state, _, _, context in
        guard let context, stage != COPYFILE_ERR else { return COPYFILE_QUIT }
        let progress = Unmanaged<CopyFileProgress>.fromOpaque(context).takeUnretainedValue()
        if progress.isCancelled { return COPYFILE_QUIT }
        if what == COPYFILE_COPY_DATA { progress.report(progress.finishedBytes + copiedBytes(state)) }
        return COPYFILE_CONTINUE
    }

    private func report(_ bytes: Int64) {
        let copied = min(bytes, total)
        guard let onBytes = control.onBytes, copied > reportedBytes else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        guard now - lastReport >= Self.reportInterval else { return }
        lastReport = now
        reportedBytes = copied
        onBytes(copied, total)
    }

    private static func copiedBytes(_ state: copyfile_state_t?) -> Int64 {
        var bytes: off_t = 0
        guard let state, copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &bytes) == 0 else { return 0 }
        return bytes
    }
}
