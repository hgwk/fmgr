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
            applyCurrentFilter(preferredSelection: preFindSelectedPath)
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
        applyCurrentFilter(preferredSelection: nil)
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

    func applyCurrentFilter(preferredSelection: String? = nil) {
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
            let currentSelected = tab.viewMode == .grid ? gridVC.selectedEntries().first?.path : listVC.selectedEntries().first?.path
            let selected = preferredSelection ?? currentSelected
            let nextSelected: String?
            if let selected, filtered.contains(where: { $0.path == selected }) {
                nextSelected = selected
            } else if isFiltering {
                nextSelected = filtered.first?.path
            } else {
                nextSelected = nil
            }
            let emptyMessage = isFiltering ? "No matching items" : (tab.viewMode == .grid ? "Folder is empty" : "Empty folder")
            if tab.viewMode == .grid {
                gridVC.setOfficeLockedKeys(lockedKeys)
                gridVC.setFoldedVersionCounts(versioned.foldedCountByPath, expandedPaths: versioned.expandedPaths)
                gridVC.update(entries: filtered, selectedPath: nextSelected, emptyMessage: emptyMessage)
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
                    selectedPath: nextSelected,
                    emptyMessage: emptyMessage
                )
                findBar.updateCount(matched: filtered.count, total: base.count, hasQuery: isFiltering)
                updateStatusBar(entries: filtered, selected: listVC.selectedEntries())
            }
        case .column:
            let fold = session.isFoldingSidecars
            foldedSidecarCount = fold ? SidecarAndLockFilter.hiddenSidecarCount(in: columnVC.activeColumnAllEntries) : 0
            columnVC.expandedVersionKeys = expandedVersionKeys
            let counts = columnVC.applyFilter(query: findQuery, preferredSelection: preferredSelection)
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

    func refreshFindCount() {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list, .grid:
            findBar.updateCount(matched: displayedEntries.count, total: entries.count, hasQuery: isFiltering)
        case .column:
            let counts = columnVC.applyFilter(query: findQuery)
            findBar.updateCount(matched: counts.matched, total: counts.total, hasQuery: isFiltering)
        }
    }
}
