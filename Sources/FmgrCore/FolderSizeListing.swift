import Foundation

/// Calculated subfolder sizes for the one folder a pane is showing. Memory only; never saved with the session.
public struct FolderSizeListing: Sendable {
    public enum Cell: Equatable, Sendable {
        case pending
        case size(FolderSizeResult)

        public var text: String {
            switch self {
            case .pending: return "…"
            case let .size(result): return result.columnText
            }
        }

        public var toolTip: String? {
            switch self {
            case .pending: return nil
            case let .size(result): return result.tooltipText
            }
        }
    }

    public struct Update: Sendable {
        public let changedPaths: Set<String>
        public let completed: Int
        public let total: Int
        public let isFinished: Bool
    }

    private var context: SelectionContext?
    private var batch: FolderSizeBatch?
    private var cells: [String: Cell] = [:]
    private var modifiedAt: [String: Date] = [:]
    /// Changes only when a batch ends, so rows do not jump while sizes are still arriving.
    public private(set) var sortBytes: [String: Int64] = [:]

    public init() {}

    public var isCalculating: Bool { batch != nil }
    public var isEmpty: Bool { cells.isEmpty && batch == nil }

    public static func canCalculate(_ entry: FileEntry) -> Bool {
        entry.isTraversableDirectory && !entry.isSymlink
    }

    public func cell(for path: String) -> Cell? {
        cells.isEmpty ? nil : cells[path]
    }

    /// Replaces any earlier run. Returns `nil`, changing nothing, when there is no folder to size.
    public mutating func begin(
        in tab: TabState,
        entries: [FileEntry],
        measure: @escaping FolderSizeBatch.Measure = FolderSizeBatch.measureLocalFolder
    ) -> FolderSizeBatch? {
        let folders = entries.filter(Self.canCalculate)
        guard !folders.isEmpty else { return nil }
        batch?.cancel()
        context = SelectionContext(tab: tab)
        cells = Dictionary(folders.map { ($0.path, .pending) }, uniquingKeysWith: { first, _ in first })
        modifiedAt = Dictionary(folders.compactMap { entry in entry.modifiedAt.map { (entry.path, $0) } }, uniquingKeysWith: { first, _ in first })
        let next = FolderSizeBatch(paths: folders.map(\.path), measure: measure)
        batch = next
        return next
    }

    /// Takes over finished sizes; `nil` when `source` is no longer the current run.
    public mutating func absorb(_ source: FolderSizeBatch) -> Update? {
        guard batch === source else { return nil }
        let progress = source.drain()
        // A folder that left the listing meanwhile has no cell any more.
        let changed = progress.results.filter { cells[$0.key] != nil }
        for (path, result) in changed { cells[path] = result.map(Cell.size) }
        if progress.isFinished {
            batch = nil
            sortBytes = cells.compactMapValues { cell in
                if case let .size(result) = cell { return result.bytes }
                return nil
            }
        }
        return Update(changedPaths: Set(changed.keys), completed: progress.completed, total: progress.total, isFinished: progress.isFinished)
    }

    /// After a refresh of the same folder: forgets subfolders that are gone or were modified since they were sized.
    public mutating func keepUnchanged(in entries: [FileEntry]) {
        guard !cells.isEmpty else { return }
        var kept: Set<String> = []
        for entry in entries where Self.canCalculate(entry) {
            let path = entry.path
            if cells[path] == .pending || (cells[path] != nil && modifiedAt[path] == entry.modifiedAt) { kept.insert(path) }
        }
        cells = cells.filter { kept.contains($0.key) }
        sortBytes = sortBytes.filter { kept.contains($0.key) }
    }

    /// True when the sizes belong to another tab or folder and must be dropped.
    public func isStale(for tab: TabState) -> Bool {
        context != nil && !SelectionContext(tab: tab).isSameFolder(as: context)
    }

    public mutating func reset() {
        batch?.cancel()
        self = FolderSizeListing()
    }
}
