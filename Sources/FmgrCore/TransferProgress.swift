import Foundation

public struct TransferProgress: Equatable, Sendable {
    /// Items already processed, not counting the current one.
    public let completed: Int
    public let total: Int
    /// The current item, or the item inside it that a folder merge has reached.
    public let currentName: String
    /// Bytes of the current item; nil unless it is being copied byte by byte to another volume.
    public let copiedBytes: Int64?
    public let totalBytes: Int64?
    public let isMerging: Bool

    public init(
        completed: Int,
        total: Int,
        currentName: String,
        copiedBytes: Int64? = nil,
        totalBytes: Int64? = nil,
        isMerging: Bool = false
    ) {
        self.completed = completed
        self.total = total
        self.currentName = currentName
        self.copiedBytes = copiedBytes
        self.totalBytes = totalBytes
        self.isMerging = isMerging
    }

    /// For example `Copying…`, or `Merging…` while a folder is merged.
    public func title(verb: String) -> String { "\(isMerging ? "Merging" : verb)…" }

    /// For example `2 of 5`.
    public var positionText: String { "\(min(completed + 1, total)) of \(total)" }

    /// From 0 to 1; nil while the size is unknown.
    public var fraction: Double? {
        guard let copiedBytes, let totalBytes, totalBytes > 0 else { return nil }
        return min(1, max(0, Double(copiedBytes) / Double(totalBytes)))
    }

    /// For example `148 MB / 512 MB`; nil while the size is unknown.
    public var bytesText: String? {
        guard let copiedBytes, let totalBytes, totalBytes > 0 else { return nil }
        let copied = ByteCountFormatter.string(fromByteCount: copiedBytes, countStyle: .file)
        let all = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        return "\(copied) / \(all)"
    }

    /// For example `Copying 2 of 5…` or `Copying 2 of 5 — 148 MB / 512 MB…`.
    public func statusText(verb: String) -> String {
        let position = "\(isMerging ? "Merging" : verb) \(positionText)"
        return bytesText.map { "\(position) — \($0)…" } ?? "\(position)…"
    }
}
