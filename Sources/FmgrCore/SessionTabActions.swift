import Foundation

extension SessionController {
    // MARK: - Pinned Folders & Quick Jump

    public func togglePinFolder(_ path: String) {
        let normalized = DirectoryHistory.normalize(path)
        mutateWorkspace { ws in
            if let idx = ws.pinnedFolders.firstIndex(of: normalized) {
                ws.pinnedFolders.remove(at: idx)
                ws.bookmarkSectionByPath?.removeValue(forKey: normalized)
                if ws.bookmarkSectionByPath?.isEmpty == true { ws.bookmarkSectionByPath = nil }
            } else {
                ws.pinnedFolders.append(normalized)
            }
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

    // MARK: - Tabs

    @discardableResult
    public func openTab(
        path: String,
        in side: PaneSide? = nil,
        activate: Bool = true
    ) -> TabState {
        let targetSide = side ?? activePaneSide
        let normalized = DirectoryHistory.normalize(path)
        let current = activeTab(in: targetSide)
        let tab = TabState(
            path: normalized,
            viewMode: current?.viewMode ?? .list,
            sortKey: current?.sortKey ?? .name,
            sortAscending: current?.sortAscending ?? true,
            showHidden: current?.showHidden ?? false,
            isPinned: false
        )
        mutateWorkspace { ws in
            if targetSide == .right && !ws.splitEnabled {
                ws.splitEnabled = true
            }
            var pane = ws.pane(for: targetSide)
            pane.tabs.append(tab)
            if activate {
                pane.activeTabID = tab.id
                ws.activePane = targetSide
            }
            ws.setPane(pane, for: targetSide)
        }
        mutateSnapshot { $0.visitHistory.recordVisit(path: normalized) }
        scheduleSave()
        return tab
    }

    @discardableResult
    public func closeTab(id: UUID? = nil, in side: PaneSide? = nil) -> Bool {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        guard currentPane.tabs.count > 1 else { return false }
        let targetID = id ?? currentPane.activeTabID
        guard let index = currentPane.tabs.firstIndex(where: { $0.id == targetID }) else {
            return false
        }
        let closed = currentPane.tabs[index]
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            pane.tabs.remove(at: index)
            if pane.activeTabID == targetID {
                let nextIdx = min(index, pane.tabs.count - 1)
                pane.activeTabID = pane.tabs[nextIdx].id
            }
            ws.setPane(pane, for: targetSide)
            ws.pushClosedTab(ClosedTabRecord(tab: closed, pane: targetSide, index: index))
        }
        return true
    }

    public func closeOtherTabs(keeping id: UUID, in side: PaneSide) {
        let currentPane = pane(for: side)
        guard currentPane.tabs.contains(where: { $0.id == id }) else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: side)
            for (idx, tab) in pane.tabs.enumerated() where tab.id != id && !tab.isPinned {
                ws.pushClosedTab(ClosedTabRecord(tab: tab, pane: side, index: idx))
            }
            pane.tabs.removeAll { $0.id != id && !$0.isPinned }
            pane.activeTabID = id
            ws.setPane(pane, for: side)
        }
    }

    @discardableResult
    public func reopenClosedTab() -> TabState? {
        guard !activeWorkspace.closedTabs.isEmpty else { return nil }
        var restored: TabState?
        mutateWorkspace { ws in
            guard let record = ws.closedTabs.popLast() else { return }
            let targetSide: PaneSide = record.pane
            if targetSide == .right && !ws.splitEnabled {
                ws.splitEnabled = true
            }
            var pane = ws.pane(for: targetSide)
            let insertIndex = min(max(0, record.index), pane.tabs.count)
            pane.tabs.insert(record.tab, at: insertIndex)
            pane.normalizePinnedOrder()
            pane.activeTabID = record.tab.id
            ws.activePane = targetSide
            ws.setPane(pane, for: targetSide)
            restored = record.tab
        }
        return restored
    }

    public func selectTab(id: UUID, in side: PaneSide) {
        let currentPane = pane(for: side)
        guard currentPane.tabs.contains(where: { $0.id == id }) else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: side)
            pane.activeTabID = id
            ws.setPane(pane, for: side)
            ws.activePane = side
        }
    }

    public func togglePinTab(id: UUID? = nil, in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        let targetID = id ?? currentPane.activeTabID
        guard let idx = currentPane.tabs.firstIndex(where: { $0.id == targetID }) else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            let nextPinned = !pane.tabs[idx].isPinned
            pane.tabs[idx].isPinned = nextPinned
            pane.tabs[idx].pinnedPath = nextPinned ? pane.tabs[idx].currentPath : nil
            pane.normalizePinnedOrder()
            ws.setPane(pane, for: targetSide)
        }
    }

    public func resetPinnedTab(id: UUID? = nil, in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        let targetID = id ?? currentPane.activeTabID
        guard let tab = currentPane.tabs.first(where: { $0.id == targetID }),
              let home = tab.effectivePinnedPath,
              DirectoryHistory.normalize(tab.currentPath) != home else { return }
        navigate(to: home, in: targetSide, tabID: targetID)
    }

    public func openLocationFromShortcut(path: String, in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        let normalized = DirectoryHistory.normalize(path)
        if let active = activeTab(in: targetSide), active.isPinned, let home = active.effectivePinnedPath,
           normalized != home, normalized != DirectoryHistory.normalize(active.currentPath) {
            openTab(path: normalized, in: targetSide, activate: true); return
        }
        navigate(to: normalized, in: targetSide)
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

    public func toggleShowHidden(in side: PaneSide? = nil) {
        let targetSide = side ?? activePaneSide
        guard let idx = pane(for: targetSide).activeTabIndex else { return }
        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            pane.tabs[idx].showHidden.toggle()
            ws.setPane(pane, for: targetSide)
        }
    }
}
