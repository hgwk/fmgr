import Foundation

extension SessionController {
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
        // A jump, not browsing: Sync Navigation leaves the other pane alone.
        navigate(to: normalized, in: targetSide, syncsOtherPane: false)
    }
}
