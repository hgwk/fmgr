import Foundation

public struct TabState: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var history: DirectoryHistory
    public var selectedPath: String?
    public var viewMode: ViewMode
    public var sortKey: FileSortKey
    public var sortAscending: Bool
    public var groupByDate: Bool?
    public var showHidden: Bool
    public var isPinned: Bool
    public var pinnedPath: String?

    public init(
        id: UUID = UUID(),
        path: String,
        selectedPath: String? = nil,
        viewMode: ViewMode = .list,
        sortKey: FileSortKey = .name,
        sortAscending: Bool = true,
        groupByDate: Bool? = nil,
        showHidden: Bool = false,
        isPinned: Bool = false,
        pinnedPath: String? = nil
    ) {
        self.id = id
        self.history = DirectoryHistory(initialPath: path)
        self.selectedPath = selectedPath.map(DirectoryHistory.normalize)
        self.viewMode = viewMode
        self.sortKey = sortKey
        self.sortAscending = sortAscending
        self.groupByDate = groupByDate
        self.showHidden = showHidden
        self.isPinned = isPinned
        self.pinnedPath = pinnedPath.map(DirectoryHistory.normalize)
    }

    public var currentPath: String {
        history.currentPath
    }

    public var isGroupedByDate: Bool {
        groupByDate ?? false
    }

    public var effectivePinnedPath: String? {
        guard isPinned else { return nil }
        return DirectoryHistory.normalize(pinnedPath ?? currentPath)
    }

    public var isAtPinnedHome: Bool {
        guard let home = effectivePinnedPath else { return false }
        return DirectoryHistory.normalize(currentPath) == home
    }

    public var title: String {
        DirectoryHistory.displayTitle(for: currentPath)
    }
}

public struct ClosedTabRecord: Codable, Equatable, Sendable {
    public let tab: TabState
    public let pane: PaneSide
    public let index: Int

    public init(tab: TabState, pane: PaneSide, index: Int) {
        self.tab = tab
        self.pane = pane
        self.index = index
    }
}
