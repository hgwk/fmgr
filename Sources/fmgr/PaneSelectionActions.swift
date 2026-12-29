import AppKit
import FmgrCore

extension PaneViewController {
    func selectAllEntries() {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list: listVC.selectAll()
        case .column: columnVC.selectAll()
        case .grid: gridVC.selectAll()
        }
    }

    @objc func deselectAll(_ sender: Any?) {
        clearSelection()
    }

    @objc func invertSelection(_ sender: Any?) {
        let visible = visibleEntriesForSelection()
        guard !visible.isEmpty else { return }
        let selected = Set(selectedEntriesForSelection().map(\.path))
        let inverted = SelectionPatternMatcher.invertedPaths(allPaths: visible.map(\.path), selectedPaths: selected)
        applySelectedPaths(inverted)
    }

    @objc func selectByPattern(_ sender: Any?) {
        let visible = visibleEntriesForSelection()
        guard !visible.isEmpty else { return }
        guard let pattern = FileActionPrompts.promptForText(
            window: view.window,
            title: "Select by Pattern",
            message: "Match filenames by substring or glob (* and ?). Case-insensitive.",
            initialValue: "",
            confirmTitle: "Select"
        ) else { return }
        let pairs = visible.map { (name: $0.name, path: $0.path) }
        let matches = SelectionPatternMatcher.matchingPaths(in: pairs, pattern: pattern)
        guard !matches.isEmpty else {
            showTransientStatus("No items matched \"\(pattern)\"")
            return
        }
        applySelectedPaths(matches)
    }

    private func visibleEntriesForSelection() -> [FileEntry] {
        guard let tab = session.activeTab(in: side) else { return [] }
        return tab.viewMode == .column ? columnVC.activeColumnDisplayedEntries() : displayedEntries
    }

    private func selectedEntriesForSelection() -> [FileEntry] {
        guard let tab = session.activeTab(in: side) else { return [] }
        return tab.viewMode == .column ? columnVC.activeColumnSelectedEntries() : selectedEntries()
    }

    private func applySelectedPaths(_ paths: [String]) {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list: listVC.selectPaths(paths)
        case .column: columnVC.selectPaths(paths)
        case .grid: gridVC.selectPaths(paths)
        }
    }

    func clearSelection() {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list: listVC.deselectAll()
        case .column: columnVC.deselectAll()
        case .grid: gridVC.deselectAll()
        }
        session.setSelectedPath(nil, in: side)
        updateStatusBar(entries: displayedEntries, selected: [])
        onSelectionUpdated?([])
    }

    func handleEscapeKey() -> Bool {
        if isFindBarVisible {
            dismissFindBar(focusList: true)
            return true
        }
        if !selectedEntries().isEmpty {
            clearSelection()
            return true
        }
        return false
    }
}
