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
