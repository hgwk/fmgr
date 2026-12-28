import Foundation

extension SessionController {
    /// Creates an isolated non-persisting session seeded from the active workspace's context.
    public func makeDetachedCopy(initialPath: String? = nil) -> SessionController {
        let src = activeWorkspace
        let srcTab = activeTab()
        let startPath = DirectoryHistory.normalize(initialPath ?? srcTab?.currentPath ?? NSHomeDirectory())
        let tab = TabState(
            path: startPath,
            viewMode: srcTab?.viewMode ?? .list,
            sortKey: srcTab?.sortKey ?? .name,
            sortAscending: srcTab?.sortAscending ?? true,
            groupByDate: srcTab?.groupByDate,
            showHidden: srcTab?.showHidden ?? false
        )
        let clonedWS = WorkspaceState(
            name: src.name,
            badge: src.badge,
            leftPane: PaneState(tabs: [tab]),
            rightPane: PaneState(tabs: [TabState(path: startPath, viewMode: tab.viewMode, sortKey: tab.sortKey, sortAscending: tab.sortAscending, groupByDate: tab.groupByDate, showHidden: tab.showHidden)]),
            splitEnabled: false,
            splitRatio: 0.5,
            activePane: .left,
            pinnedFolders: src.pinnedFolders,
            bookmarkSectionOrder: src.bookmarkSectionOrder,
            bookmarkSectionByPath: src.bookmarkSectionByPath,
            bookmarkMarks: src.bookmarkMarks,
            bookmarkLabels: src.bookmarkLabels,
            autoNestBookmarks: src.autoNestBookmarks,
            collapsedBookmarkPaths: src.collapsedBookmarkPaths
        )
        let detachedSnapshot = SessionSnapshot(
            workspaces: [clonedWS],
            activeWorkspaceID: clonedWS.id,
            visitHistory: snapshot.visitHistory,
            isInspectorVisible: snapshot.isInspectorVisible,
            isBookmarksBarVisible: snapshot.isBookmarksBarVisible,
            isSidebarVisible: snapshot.isSidebarVisible,
            isLocationsCollapsed: snapshot.isLocationsCollapsed,
            isDownloadsCollapsed: snapshot.isDownloadsCollapsed,
            foldSidecars: snapshot.foldSidecars,
            foldOlderVersions: snapshot.foldOlderVersions,
            bookmarkMarkColors: snapshot.bookmarkMarkColors,
            preferredTerminalBundleID: snapshot.preferredTerminalBundleID
        )
        return SessionController(snapshot: detachedSnapshot, store: store, persistsToDisk: false)
    }
}
