import AppKit
import FmgrCore

extension PaneViewController {
    var isFindBarVisible: Bool {
        findBarHeightConstraint.constant > 0
    }

    var isFiltering: Bool {
        !findQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func presentFindBar() {
        if !isFindBarVisible {
            preFindSelectedPath = selectedEntries().first?.path
            findBarHeightConstraint.constant = FindBarView.expandedHeight
            findBar.isHidden = false
            view.layoutSubtreeIfNeeded()
        }
        refreshFindCount()
        findBar.focusField()
    }

    func dismissFindBar(focusList: Bool = true) {
        let wasFiltering = isFiltering
        findQuery = ""
        findBar.clear()
        columnVC.clearFilterState()
        findBarHeightConstraint.constant = 0
        findBar.isHidden = true
        if wasFiltering {
            applyCurrentFilter(preferredSelection: preFindSelectedPath, reveal: true)
        }
        preFindSelectedPath = nil
        if focusList {
            focusContent()
        }
    }

    func resetFindBarForNavigation() {
        guard isFindBarVisible || !findQuery.isEmpty else { return }
        findQuery = ""
        findBar.clear()
        columnVC.clearFilterState()
        findBarHeightConstraint.constant = 0
        findBar.isHidden = true
        preFindSelectedPath = nil
    }

    func handleFindQueryChange(_ query: String) {
        findQuery = query
        applyCurrentFilter(preferredSelection: nil, reveal: true)
    }

    func toggleVersionStack(for entry: FileEntry) {
        guard let parsed = VersionStackGrouper.parseVersion(for: entry.name, isTraversableDirectory: entry.isTraversableDirectory) else { return }
        if expandedVersionKeys.contains(parsed.key) {
            expandedVersionKeys.remove(parsed.key)
        } else {
            expandedVersionKeys.insert(parsed.key)
        }
        columnVC.expandedVersionKeys = expandedVersionKeys
        applyCurrentFilter(preferredSelection: selectedEntries().first?.path)
    }

    /// Keeps the live selection unless `preferredSelection` names a different visible item.
    /// `loadedFolder` is set only when `entries` were just read from disk; `reveal` scrolls to a kept selection.
    func applyCurrentFilter(preferredSelection: String? = nil, loadedFolder: String? = nil, reveal: Bool = false) {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list, .grid:
            let lockedKeys = SidecarAndLockFilter.officeLockedKeys(in: entries)
            let fold = session.isFoldingSidecars
            let sidecarFiltered = SidecarAndLockFilter.filter(entries, foldSidecars: fold)
            let diffFiltered = hideIdenticalInCompare
                ? sidecarFiltered.filter { diffBadges[DirectoryDiff.canonicalKey($0.name)] != .identical }
                : sidecarFiltered
            let versioned = VersionStackGrouper.fold(diffFiltered, foldOlderVersions: session.isFoldingOlderVersions, expandedKeys: expandedVersionKeys)
            let base = versioned.visibleEntries
            foldedSidecarCount = fold ? SidecarAndLockFilter.hiddenSidecarCount(in: entries) : 0
            foldedVersionCount = versioned.totalFoldedCount
            let filtered = FolderEntryFilter.filter(base, query: findQuery)
            displayedEntries = filtered
            let isGrid = tab.viewMode == .grid
            let previousContext = isGrid ? gridVC.selectionContext : listVC.selectionContext
            // While another folder is loading, `entries` still belong to the previous one.
            let context = SelectionContext(tab: tab, folder: loadedFolder ?? previousContext?.folder)
            let live = (isGrid ? gridVC.selectedEntries() : listVC.selectedEntries()).map(\.path)
            let isSameFolder = context.isSameFolder(as: previousContext)
            let remembered = isSameFolder ? [] : session.restoredSelection(in: side)
            var selection = SelectionRestorer.mode(
                targetPath: preferredSelection,
                liveSelected: live,
                visibleEntries: filtered,
                isSameFolder: isSameFolder,
                remembered: remembered
            )
            moveSelectionAnchor(live: isSameFolder ? live : remembered, surviving: selection.paths)
            if isFiltering, selection.paths.isEmpty { selection = .explicit(path: filtered.first?.path) }
            let revealsKept = !selection.isExplicit && (reveal || context != previousContext)
            let emptyMessage = isFiltering ? "No matching items" : (tab.viewMode == .grid ? "Folder is empty" : "Empty folder")
            if tab.viewMode == .grid {
                gridVC.setOfficeLockedKeys(lockedKeys)
                gridVC.setFoldedVersionCounts(versioned.foldedCountByPath, expandedPaths: versioned.expandedPaths)
                gridVC.update(entries: filtered, selection: selection, emptyMessage: emptyMessage)
                gridVC.selectionContext = context
                if revealsKept { gridVC.revealSelection() }
                findBar.updateCount(matched: filtered.count, total: base.count, hasQuery: isFiltering)
                updateStatusBar(entries: filtered, selected: gridVC.selectedEntries())
            } else {
                listVC.setOfficeLockedKeys(lockedKeys)
                listVC.setFoldedVersionCounts(versioned.foldedCountByPath, expandedPaths: versioned.expandedPaths)
                listVC.isGroupedByDate = tab.isGroupedByDate
                listVC.update(
                    entries: filtered,
                    sortKey: tab.sortKey,
                    ascending: tab.sortAscending,
                    selection: selection,
                    emptyMessage: emptyMessage
                )
                listVC.selectionContext = context
                if revealsKept { listVC.revealSelection() }
                findBar.updateCount(matched: filtered.count, total: base.count, hasQuery: isFiltering)
                updateStatusBar(entries: filtered, selected: listVC.selectedEntries())
            }
        case .column:
            let fold = session.isFoldingSidecars
            foldedSidecarCount = fold ? SidecarAndLockFilter.hiddenSidecarCount(in: columnVC.activeColumnAllEntries) : 0
            columnVC.expandedVersionKeys = expandedVersionKeys
            let counts = applyColumnFilter(preferredSelection: preferredSelection)
            foldedVersionCount = columnVC.activeFoldedVersionCount
            findBar.updateCount(matched: counts.matched, total: counts.total, hasQuery: isFiltering)
            if isFiltering {
                statusLabel.stringValue = "\(counts.matched) of \(counts.total) items"
            } else {
                let totalFolded = foldedSidecarCount + foldedVersionCount
                let foldedNote = totalFolded > 0 ? " (\(totalFolded) folded)" : ""
                statusLabel.stringValue = "\(counts.matched) \(counts.matched == 1 ? "item" : "items")\(foldedNote)"
            }
            statusLabel.textColor = FmgrTheme.secondaryInk
        }
    }

    /// `ColumnViewController.applyFilter` selects a single item, so put a surviving selection back afterwards.
    private func applyColumnFilter(preferredSelection: String? = nil) -> (matched: Int, total: Int) {
        let live = columnVC.activeColumnSelectedEntries().map(\.path)
        let counts = columnVC.applyFilter(query: findQuery, preferredSelection: preferredSelection)
        let selection = SelectionRestorer.mode(
            targetPath: preferredSelection,
            liveSelected: live,
            visibleEntries: columnVC.activeColumnDisplayedEntries(),
            isSameFolder: true
        )
        if !selection.isExplicit, !selection.paths.isEmpty,
           selection.paths != columnVC.activeColumnSelectedEntries().map(\.path) {
            columnVC.restoreActiveSelection(selection.paths)
        }
        moveSelectionAnchor(live: live, surviving: selection.paths)
        return counts
    }

    private func moveSelectionAnchor(live: [String], surviving: [String]) {
        let current = session.activeTab(in: side)?.selectedPath
        if let anchor = SelectionRestorer.replacementAnchor(current: current, liveSelected: live, surviving: surviving) {
            session.setSelectedPath(anchor, in: side)
        }
    }

    func refreshFindCount() {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list, .grid:
            findBar.updateCount(matched: displayedEntries.count, total: entries.count, hasQuery: isFiltering)
        case .column:
            let counts = applyColumnFilter()
            findBar.updateCount(matched: counts.matched, total: counts.total, hasQuery: isFiltering)
        }
    }
}
