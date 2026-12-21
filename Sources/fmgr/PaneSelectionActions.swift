import AppKit
import FmgrCore

extension PaneViewController {
    func selectAllEntries() {
        guard let tab = session.activeTab(in: side) else { return }
        if tab.viewMode == .list {
            listVC.selectAll()
        } else {
            columnVC.selectAll()
        }
    }

    @objc func deselectAll(_ sender: Any?) {
        clearSelection()
    }

    func clearSelection() {
        guard let tab = session.activeTab(in: side) else { return }
        if tab.viewMode == .list {
            listVC.deselectAll()
        } else {
            columnVC.deselectAll()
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
