import Foundation

extension SessionController {
    /// Selection brought back by Back, Forward, or a history jump; empty once anything else is selected or opened.
    public func restoredSelection(in side: PaneSide) -> [String] {
        restoredSelections[pane(for: side).activeTabID] ?? []
    }

    /// Call before `tab` moves to another folder.
    func rememberSelection(of tab: TabState, in side: PaneSide) {
        guard let paths = liveSelectionProviders[side]?(tab) ?? requestedSelection(of: tab) else { return }
        if selectionMemories[tab.id] == nil { forgetSelectionsOfRemovedTabs() }
        selectionMemories[tab.id, default: FolderSelectionMemory()].record(paths, for: tab.currentPath)
    }

    /// Moves the active tab within its history and brings back what was selected at the destination.
    func moveInHistory(
        of side: PaneSide,
        _ move: (inout DirectoryHistory) -> String?
    ) -> String? {
        guard let tab = activeTab(in: side), let idx = pane(for: side).activeTabIndex else { return nil }
        var history = tab.history
        guard let destination = move(&history) else { return nil }
        rememberSelection(of: tab, in: side)
        let remembered = selectionMemories[tab.id]?.paths(for: destination) ?? []
        restoredSelections[tab.id] = remembered.isEmpty ? nil : remembered
        mutateWorkspace { ws in
            var pane = ws.pane(for: side)
            pane.tabs[idx].history = history
            pane.tabs[idx].selectedPath = remembered.first.map(DirectoryHistory.normalize)
            ws.setPane(pane, for: side)
        }
        mutateSnapshot { $0.visitHistory.recordVisit(path: destination) }
        scheduleSave()
        mirrorNavigation(from: tab.currentPath, in: side)
        return destination
    }

    /// Used while the folder is not on screen (still loading, or a background tab). `nil` means unknown.
    private func requestedSelection(of tab: TabState) -> [String]? {
        if let restored = restoredSelections[tab.id] { return restored }
        guard let selected = tab.selectedPath,
              let parent = DirectoryHistory.parentPath(of: selected),
              SelectionPatternMatcher.canonicalPathKey(parent) == SelectionPatternMatcher.canonicalPathKey(tab.currentPath)
        else { return nil }
        return [selected]
    }

    private func forgetSelectionsOfRemovedTabs() {
        let known = Set(snapshot.workspaces.flatMap { ws in
            (ws.leftPane.tabs + ws.rightPane.tabs + ws.closedTabs.map(\.tab)).map(\.id)
        })
        selectionMemories = selectionMemories.filter { known.contains($0.key) }
        restoredSelections = restoredSelections.filter { known.contains($0.key) }
    }
}
