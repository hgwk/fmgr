import AppKit
import FmgrCore

extension PaneViewController {
    /// `fmgr select`: reloads the current folder, which may hold brand-new files, and selects `paths` in it.
    func reloadAndSelect(_ paths: [String]) {
        guard let tab = session.activeTab(in: side), let first = paths.first else { return }
        let tabID = tab.id, folder = tab.currentPath
        // A filter could hide the requested items.
        resetFindBarForNavigation()
        session.setSelectedPath(first, in: side)
        let forward = onEntriesLoaded
        onEntriesLoaded = { [weak self] in
            guard let self else { return }
            self.onEntriesLoaded = forward
            forward?()
            // Column View restores its scroll position after this callback, so select on the next turn.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let current = self.session.activeTab(in: self.side),
                          current.id == tabID, current.currentPath == folder else { return }
                    self.selectAndReport(paths, viewMode: current.viewMode)
                }
            }
        }
        reloadCurrentDirectory(force: true)
    }

    private func selectAndReport(_ paths: [String], viewMode: ViewMode) {
        let selectedCount: Int
        switch viewMode {
        case .list:
            listVC.selectPaths(paths)
            selectedCount = listVC.selectedEntries().count
        case .column:
            // Selects without opening a selected folder.
            columnVC.selectPaths(paths)
            selectedCount = columnVC.activeColumnSelectedEntries().count
        case .grid:
            gridVC.selectPaths(paths)
            selectedCount = gridVC.selectedEntries().count
        }
        if selectedCount < paths.count {
            showTransientStatus("Selected \(selectedCount) of \(paths.count); the rest are hidden or folded", duration: 4)
        }
    }
}
