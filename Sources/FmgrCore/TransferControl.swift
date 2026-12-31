import Foundation

/// Lets a caller stop a copy partway through a file and follow its bytes.
public struct TransferControl: Sendable {
    public static let none = TransferControl()

    public let isCancelled: @Sendable () -> Bool
    /// Called only for byte-by-byte copies, never for renames or clones, which finish at once.
    public let onBytes: (@Sendable (_ copied: Int64, _ total: Int64) -> Void)?

    public init(
        isCancelled: @escaping @Sendable () -> Bool = { false },
        onBytes: (@Sendable (_ copied: Int64, _ total: Int64) -> Void)? = nil
    ) {
        self.isCancelled = isCancelled
        self.onBytes = onBytes
    }
}

public enum CopyFileError: Error, LocalizedError, Equatable, Sendable {
    case cancelled
    case failed(name: String, reason: String)
    case locked(name: String)
    case sourceNotRemovable(name: String)
    case volumeRoot(name: String)
    case sourceNotFullyRemoved(name: String, copyPath: String, reason: String)

    public var errorDescription: String? {
        switch self {
        case .cancelled: return "The copy was stopped."
        case let .failed(name, reason): return "\"\(name)\" could not be copied: \(reason)"
        case let .locked(name): return "Nothing was moved because \"\(name)\" is locked."
        case let .sourceNotRemovable(name):
            return "Nothing was moved because \"\(name)\" cannot be deleted from its current location. Copy it instead."
        case let .volumeRoot(name): return "\"\(name)\" is a disk and cannot be moved. Copy it instead."
        case let .sourceNotFullyRemoved(name, copyPath, reason):
            return "\"\(name)\" was copied, but the original could not be fully removed: \(reason)\nComplete copy: \(copyPath)"
        }
    }
}
