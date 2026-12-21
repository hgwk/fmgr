import Foundation

extension SessionController {
    /// Selects tab at 0-based index (`selectLast: true` handles ⌘9).
    @discardableResult
    public func selectTab(atIndex index: Int, in side: PaneSide? = nil, selectLast: Bool = false) -> Bool {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        guard !currentPane.tabs.isEmpty else { return false }
        let resolved = selectLast ? currentPane.tabs.count - 1 : index
        guard currentPane.tabs.indices.contains(resolved) else { return false }
        selectTab(id: currentPane.tabs[resolved].id, in: targetSide)
        return true
    }

    /// Reorders a tab within its own pinned/regular group (insertion index is in full `pane.tabs` coordinates).
    @discardableResult
    public func moveTab(id: UUID, toIndex insertionIndex: Int, in side: PaneSide? = nil) -> Bool {
        let targetSide = side ?? activePaneSide
        let currentPane = pane(for: targetSide)
        guard let sourceIndex = currentPane.tabs.firstIndex(where: { $0.id == id }) else { return false }
        let moving = currentPane.tabs[sourceIndex]
        let pinnedCount = currentPane.tabs.filter(\.isPinned).count
        let lowerBound = moving.isPinned ? 0 : pinnedCount
        let upperBound = moving.isPinned ? pinnedCount : currentPane.tabs.count
        let clampedInsert = min(max(insertionIndex, lowerBound), upperBound)
        let destinationIndex = clampedInsert > sourceIndex ? clampedInsert - 1 : clampedInsert
        guard destinationIndex != sourceIndex else { return false }

        mutateWorkspace { ws in
            var pane = ws.pane(for: targetSide)
            let item = pane.tabs.remove(at: sourceIndex)
            pane.tabs.insert(item, at: destinationIndex)
            pane.normalizePinnedOrder()
            ws.setPane(pane, for: targetSide)
        }
        return true
    }

    public func movePinnedFolder(fromIndex: Int, toIndex insertionIndex: Int) {
        let folders = activeWorkspace.pinnedFolders
        guard folders.indices.contains(fromIndex) else { return }
        let clamped = min(max(insertionIndex, 0), folders.count)
        let dest = clamped > fromIndex ? clamped - 1 : clamped
        guard dest != fromIndex else { return }
        mutateWorkspace { ws in
            let item = ws.pinnedFolders.remove(at: fromIndex)
            ws.pinnedFolders.insert(item, at: dest)
        }
    }

    /// Inserts normalized directory paths into the active workspace's bookmarks without duplicates.
    @discardableResult
    public func addPinnedFolders(_ paths: [String], at index: Int? = nil) -> Int {
        var existing = activeWorkspace.pinnedFolders
        var insertAt = min(max(0, index ?? existing.count), existing.count)
        var added = 0
        for raw in paths {
            let normalized = DirectoryHistory.normalize(raw)
            guard !existing.contains(normalized) else { continue }
            existing.insert(normalized, at: insertAt)
            insertAt += 1
            added += 1
        }
        guard added > 0 else { return 0 }
        mutateWorkspace { ws in
            ws.pinnedFolders = existing
        }
        return added
    }
}
