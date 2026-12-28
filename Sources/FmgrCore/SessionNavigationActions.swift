import Foundation

extension SessionController {
    // MARK: - Pinned Folders & Quick Jump

    public func togglePinFolder(_ path: String) {
        let normalized = DirectoryHistory.normalize(path)
        mutateWorkspace { ws in
            if !ws.removeBookmark(normalized) { ws.pinnedFolders.append(normalized) }
        }
    }

    public func isFolderPinned(_ path: String) -> Bool {
        let normalized = DirectoryHistory.normalize(path)
        return activeWorkspace.pinnedFolders.contains(normalized)
    }

    public func jumpCandidates(query: String, limit: Int = 30) -> [JumpCandidate] {
        snapshot.visitHistory.search(
            query: query,
            pinnedFolders: activeWorkspace.pinnedFolders,
            limit: limit
        )
    }

    public func recentFolders(limit: Int = 10, excludingPinned: Bool = false) -> [VisitEntry] {
        let excluded = excludingPinned ? activeWorkspace.pinnedFolders : []
        return snapshot.visitHistory.topEntries(limit: limit, excluding: excluded)
    }

    // MARK: - Navigation & View State

    public func navigate(
        to path: String,
        in side: PaneSide? = nil,
        tabID: UUID? = nil,
        recordVisit: Bool = true
    ) {
        let targetSide = side ?? activePaneSide
        let normalized = DirectoryHistory.normalize(path)
        let currentPane = pane(for: targetSide)
        let resolvedTabID = tabID ?? currentPane.activeTabID
        guard let idx = currentPane.tabs.firstIndex(where: { $0.id == resolvedTabID }) else { return }
        let didChangePath = currentPane.tabs[idx].currentPath != normalized
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            pane.tabs[idx].history.visit(normalized)
            pane.tabs[idx].selectedPath = nil
            ws.setPane(pane, for: targetSide)
        }
        if recordVisit && didChangePath {
            mutateSnapshot { $0.visitHistory.recordVisit(path: normalized) }
            scheduleSave()
        }
    }

    @discardableResult
    public func goBack(in side: PaneSide? = nil) -> String? {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        guard let idx = currentPane.activeTabIndex,
              currentPane.tabs[idx].history.canGoBack else { return nil }
        var destination: String?
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            destination = pane.tabs[idx].history.goBack()
            ws.setPane(pane, for: targetSide)
        }
        if let destination {
            mutateSnapshot { $0.visitHistory.recordVisit(path: destination) }
            scheduleSave()
        }
        return destination
    }

    @discardableResult
    public func goForward(in side: PaneSide? = nil) -> String? {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        guard let idx = currentPane.activeTabIndex,
              currentPane.tabs[idx].history.canGoForward else { return nil }
        var destination: String?
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            destination = pane.tabs[idx].history.goForward()
            ws.setPane(pane, for: targetSide)
        }
        if let destination {
            mutateSnapshot { $0.visitHistory.recordVisit(path: destination) }
            scheduleSave()
        }
        return destination
    }

    @discardableResult
    public func jumpTabHistory(to targetIndex: Int, in side: PaneSide? = nil) -> String? {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        guard let idx = currentPane.activeTabIndex,
              currentPane.tabs[idx].history.entries.indices.contains(targetIndex) else { return nil }
        var destination: String?
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            destination = pane.tabs[idx].history.jump(to: targetIndex)
            pane.tabs[idx].selectedPath = nil
            ws.setPane(pane, for: targetSide)
        }
        if let destination {
            mutateSnapshot { $0.visitHistory.recordVisit(path: destination) }
            scheduleSave()
        }
        return destination
    }

    @discardableResult
    public func goUp(in side: PaneSide? = nil) -> String? {
        let targetSide = side ?? activePaneSide
        guard let current = activeTab(in: targetSide),
              let parent = DirectoryHistory.parentPath(of: current.currentPath) else {
            return nil
        }
        navigate(to: parent, in: targetSide)
        setSelectedPath(current.currentPath, in: targetSide)
        return parent
    }

    public func setSelectedPath(_ path: String?, in side: PaneSide) {
        let normalized = path.map(DirectoryHistory.normalize)
        let currentPane = pane(for: side)
        guard let idx = currentPane.activeTabIndex,
              currentPane.tabs[idx].selectedPath != normalized else { return }
        let wsIndex = activeWorkspaceIndex
        mutateSnapshot { snap in
            var ws = snap.workspaces[wsIndex]
            var targetPane = ws.pane(for: side)
            targetPane.tabs[idx].selectedPath = normalized
            ws.setPane(targetPane, for: side)
            snap.workspaces[wsIndex] = ws
        }
        scheduleSave()
    }

    public func setViewMode(_ mode: ViewMode, in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        guard let idx = pane(for: targetSide).activeTabIndex else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            pane.tabs[idx].viewMode = mode
            ws.setPane(pane, for: targetSide)
        }
    }

    public func setSort(key: FileSortKey, ascending: Bool, in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        guard let idx = pane(for: targetSide).activeTabIndex else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            pane.tabs[idx].sortKey = key
            pane.tabs[idx].sortAscending = ascending
            ws.setPane(pane, for: targetSide)
        }
    }

    public func toggleGroupByDate(in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        guard let idx = pane(for: targetSide).activeTabIndex else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            pane.tabs[idx].groupByDate = !pane.tabs[idx].isGroupedByDate
            ws.setPane(pane, for: targetSide)
        }
    }

    public func toggleShowHidden(in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        guard let idx = pane(for: targetSide).activeTabIndex else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            pane.tabs[idx].showHidden.toggle()
            ws.setPane(pane, for: targetSide)
        }
    }

    public var isDownloadsCollapsed: Bool {
        snapshot.isDownloadsCollapsed ?? true
    }

    public func toggleDownloadsCollapsed() {
        mutateSnapshot { $0.isDownloadsCollapsed = !($0.isDownloadsCollapsed ?? true) }
        didMutate()
    }

    public var preferredTerminalBundleID: String? {
        snapshot.preferredTerminalBundleID
    }

    public func setPreferredTerminal(bundleID: String?) {
        let trimmed = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (trimmed?.isEmpty == false) ? trimmed : nil
        guard snapshot.preferredTerminalBundleID != normalized else { return }
        mutateSnapshot { $0.preferredTerminalBundleID = normalized }
        didMutate()
    }
}
