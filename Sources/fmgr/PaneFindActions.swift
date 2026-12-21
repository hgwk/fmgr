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

    func applyCurrentFilter(preferredSelection: String? = nil) {
        guard let tab = session.activeTab(in: side) else { return }
        if tab.viewMode == .list {
            let filtered = FolderEntryFilter.filter(entries, query: findQuery)
            displayedEntries = filtered
            let selected = preferredSelection ?? listVC.selectedEntries().first?.path
            let nextSelected: String?
            if let selected, filtered.contains(where: { $0.path == selected }) {
                nextSelected = selected
            } else if isFiltering {
                nextSelected = filtered.first?.path
            } else {
                nextSelected = nil
            }
            let emptyMessage = isFiltering ? "No matching items" : "Empty folder"
            listVC.update(
                entries: filtered,
                sortKey: tab.sortKey,
                ascending: tab.sortAscending,
                selectedPath: nextSelected,
                emptyMessage: emptyMessage
            )
            findBar.updateCount(matched: filtered.count, total: entries.count, hasQuery: isFiltering)
            updateStatusBar(entries: filtered, selected: listVC.selectedEntries())
        } else {
            let counts = columnVC.applyFilter(query: findQuery, preferredSelection: preferredSelection)
            findBar.updateCount(matched: counts.matched, total: counts.total, hasQuery: isFiltering)
            if isFiltering {
                statusLabel.stringValue = "\(counts.matched) of \(counts.total) items"
                statusLabel.textColor = .secondaryLabelColor
            } else {
                statusLabel.stringValue = DirectoryHistory.displayTitle(for: tab.currentPath)
                statusLabel.textColor = .secondaryLabelColor
            }
        }
    }

    func refreshFindCount() {
        guard let tab = session.activeTab(in: side) else { return }
        if tab.viewMode == .list {
            findBar.updateCount(matched: displayedEntries.count, total: entries.count, hasQuery: isFiltering)
        } else {
            let counts = columnVC.applyFilter(query: findQuery)
            findBar.updateCount(matched: counts.matched, total: counts.total, hasQuery: isFiltering)
        }
    }
}
