import Foundation

public struct PaneState: Codable, Equatable, Sendable {
    public var tabs: [TabState]
    public var activeTabID: UUID

    public init(tabs: [TabState], activeTabID: UUID? = nil) {
        precondition(!tabs.isEmpty, "PaneState requires at least one tab")
        self.tabs = tabs
        if let activeTabID, tabs.contains(where: { $0.id == activeTabID }) {
            self.activeTabID = activeTabID
        } else {
            self.activeTabID = tabs[0].id
        }
    }

    public var activeTabIndex: Int? {
        tabs.firstIndex(where: { $0.id == activeTabID })
    }

    public var activeTab: TabState? {
        guard let index = activeTabIndex else { return nil }
        return tabs[index]
    }

    public var pinnedTabs: [TabState] {
        tabs.filter(\.isPinned)
    }

    public var regularTabs: [TabState] {
        tabs.filter { !$0.isPinned }
    }

    public mutating func normalizePinnedOrder() {
        let pinned = tabs.filter(\.isPinned)
        let regular = tabs.filter { !$0.isPinned }
        tabs = pinned + regular
    }
}

public struct WorkspaceState: Codable, Equatable, Identifiable, Sendable {
    public static let maxClosedTabs = 50

    public let id: UUID
    public var name: String
    public var badge: String?
    public var leftPane: PaneState
    public var rightPane: PaneState
    public var splitEnabled: Bool
    public var splitRatio: Double
    public var activePane: PaneSide
    public var closedTabs: [ClosedTabRecord]
    public var pinnedFolders: [String]
    public var bookmarkSectionOrder: [String]?
    public var bookmarkSectionByPath: [String: String]?
    public var bookmarkMarks: [String: BookmarkMark]?
    public var bookmarkLabels: [String: String]?
    public var autoNestBookmarks: Bool?
    public var collapsedBookmarkPaths: [String]?

    public init(
        id: UUID = UUID(),
        name: String,
        badge: String? = nil,
        leftPane: PaneState,
        rightPane: PaneState,
        splitEnabled: Bool = false,
        splitRatio: Double = 0.5,
        activePane: PaneSide = .left,
        closedTabs: [ClosedTabRecord] = [],
        pinnedFolders: [String] = [],
        bookmarkSectionOrder: [String]? = nil,
        bookmarkSectionByPath: [String: String]? = nil,
        bookmarkMarks: [String: BookmarkMark]? = nil,
        bookmarkLabels: [String: String]? = nil,
        autoNestBookmarks: Bool? = nil,
        collapsedBookmarkPaths: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.badge = Self.normalizeBadge(badge)
        self.leftPane = leftPane
        self.rightPane = rightPane
        self.splitEnabled = splitEnabled
        self.splitRatio = Self.clampRatio(splitRatio)
        self.activePane = activePane
        self.closedTabs = Array(closedTabs.suffix(Self.maxClosedTabs))
        self.pinnedFolders = pinnedFolders.map(DirectoryHistory.normalize)
        self.bookmarkSectionOrder = bookmarkSectionOrder
        self.bookmarkSectionByPath = bookmarkSectionByPath
        self.bookmarkMarks = bookmarkMarks
        self.bookmarkLabels = bookmarkLabels
        self.autoNestBookmarks = autoNestBookmarks
        self.collapsedBookmarkPaths = collapsedBookmarkPaths
    }

    public var displayBadge: String? {
        Self.normalizeBadge(badge)
    }

    public var displayTitle: String {
        if let displayBadge { return "\(displayBadge) \(name)" }
        return name
    }

    public static func normalizeBadge(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    public static func clampRatio(_ ratio: Double) -> Double {
        min(max(ratio, 0.15), 0.85)
    }

    public func pane(for side: PaneSide) -> PaneState {
        side == .left ? leftPane : rightPane
    }

    public mutating func setPane(_ pane: PaneState, for side: PaneSide) {
        if side == .left {
            leftPane = pane
        } else {
            rightPane = pane
        }
    }

    public mutating func pushClosedTab(_ record: ClosedTabRecord) {
        closedTabs.append(record)
        if closedTabs.count > Self.maxClosedTabs {
            closedTabs.removeFirst(closedTabs.count - Self.maxClosedTabs)
        }
    }
}

extension WorkspaceState {
    /// Appends `path` (normalized) to the bookmarks; false when it is already there.
    public mutating func addBookmark(_ path: String) -> Bool {
        let normalized = DirectoryHistory.normalize(path)
        guard !pinnedFolders.contains(normalized) else { return false }
        pinnedFolders.append(normalized)
        return true
    }

    /// Removes `path` (normalized) and its section entry from the bookmarks; false when it was not there.
    public mutating func removeBookmark(_ path: String) -> Bool {
        let normalized = DirectoryHistory.normalize(path)
        guard let idx = pinnedFolders.firstIndex(of: normalized) else { return false }
        pinnedFolders.remove(at: idx)
        bookmarkSectionByPath?.removeValue(forKey: normalized)
        if bookmarkSectionByPath?.isEmpty == true { bookmarkSectionByPath = nil }
        bookmarkMarks?.removeValue(forKey: normalized)
        if bookmarkMarks?.isEmpty == true { bookmarkMarks = nil }
        clearBookmarkLabel(for: normalized)
        return true
    }
}

public struct WindowFrameRecord: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct SessionSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var workspaces: [WorkspaceState]
    public var activeWorkspaceID: UUID
    public var visitHistory: VisitHistory
    public var windowFrame: WindowFrameRecord?
    public var isInspectorVisible: Bool?
    public var isBookmarksBarVisible: Bool?
    public var isSidebarVisible: Bool?
    public var isLocationsCollapsed: Bool?
    public var isDownloadsCollapsed: Bool?
    public var foldSidecars: Bool?
    public var foldOlderVersions: Bool?
    public var bookmarkMarkColors: [String: String]?
    public var preferredTerminalBundleID: String?
    public var sidebarWidth: Double?
    public var inspectorWidth: Double?

    public init(
        version: Int = SessionSnapshot.currentVersion,
        workspaces: [WorkspaceState],
        activeWorkspaceID: UUID,
        visitHistory: VisitHistory = VisitHistory(),
        windowFrame: WindowFrameRecord? = nil,
        isInspectorVisible: Bool? = nil,
        isBookmarksBarVisible: Bool? = nil,
        isSidebarVisible: Bool? = nil,
        isLocationsCollapsed: Bool? = nil,
        isDownloadsCollapsed: Bool? = nil,
        foldSidecars: Bool? = nil,
        foldOlderVersions: Bool? = nil,
        bookmarkMarkColors: [String: String]? = nil,
        preferredTerminalBundleID: String? = nil,
        sidebarWidth: Double? = nil,
        inspectorWidth: Double? = nil
    ) {
        precondition(!workspaces.isEmpty, "SessionSnapshot requires at least one workspace")
        self.version = version
        self.workspaces = workspaces
        self.activeWorkspaceID = workspaces.contains(where: { $0.id == activeWorkspaceID })
            ? activeWorkspaceID
            : workspaces[0].id
        self.visitHistory = visitHistory
        self.windowFrame = windowFrame
        self.isInspectorVisible = isInspectorVisible
        self.isBookmarksBarVisible = isBookmarksBarVisible
        self.isSidebarVisible = isSidebarVisible
        self.isLocationsCollapsed = isLocationsCollapsed
        self.isDownloadsCollapsed = isDownloadsCollapsed
        self.foldSidecars = foldSidecars
        self.foldOlderVersions = foldOlderVersions
        self.bookmarkMarkColors = bookmarkMarkColors
        self.preferredTerminalBundleID = preferredTerminalBundleID
        self.sidebarWidth = sidebarWidth
        self.inspectorWidth = inspectorWidth
    }
}
