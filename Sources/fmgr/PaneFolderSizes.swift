import AppKit
import FmgrCore

extension PaneViewController {
    /// Only List View has a Size column to show the results in.
    var canCalculateFolderSizes: Bool {
        // While another folder is loading, `entries` still belong to the previous one.
        guard let tab = session.activeTab(in: side), tab.viewMode == .list, loadError == nil, !folderSizes.isCalculating,
              SelectionContext(tab: tab).isSameFolder(as: listVC.selectionContext) else { return false }
        return entries.contains(where: FolderSizeListing.canCalculate)
    }

    func calculateFolderSizes() {
        guard canCalculateFolderSizes, let tab = session.activeTab(in: side),
              let batch = folderSizes.begin(in: tab, entries: entries) else { return }
        listVC.reloadSizeColumn()
        batch.start()
        Task { [weak self] in
            var shown = -1
            while true {
                guard let update = self?.showNewFolderSizes(from: batch, lastShown: shown) else { batch.cancel(); return }
                if update.isFinished { return }
                shown = update.completed
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }

    func clearFolderSizes() {
        guard !folderSizes.isEmpty else { return }
        folderSizes.reset()
        listVC.reloadSizeColumn()
    }

    func clearFolderSizesIfMoved(to tab: TabState) {
        if folderSizes.isStale(for: tab) { clearFolderSizes() }
    }

    /// An explicit Reload also stops a running calculation; automatic refreshes keep it.
    func reloadDiscardingFolderSizes() {
        clearFolderSizes()
        reloadCurrentDirectory(force: true)
    }

    private func showNewFolderSizes(from batch: FolderSizeBatch, lastShown: Int) -> FolderSizeListing.Update? {
        guard let update = folderSizes.absorb(batch) else { return nil }
        if !update.changedPaths.isEmpty { listVC.reloadSizeColumn(paths: update.changedPaths) }
        if update.isFinished {
            finishFolderSizes(total: update.total)
        } else if update.completed != lastShown {
            showTransientStatus("Calculating folder sizes… \(update.completed)/\(update.total)", autoClear: false)
        }
        return update
    }

    private func finishFolderSizes(total: Int) {
        if let tab = session.activeTab(in: side), tab.sortKey == .size, tab.viewMode != .column {
            entries = FileEntry.sort(entries, key: .size, ascending: tab.sortAscending, folderSizes: folderSizes.sortBytes)
            applyCurrentFilter()
        }
        showTransientStatus("Calculated \(total) folder \(total == 1 ? "size" : "sizes")")
    }
}

extension MainWindowController {
    @objc func calculateFolderSizesAction(_ sender: Any?) {
        guard canCalculateFolderSizes() else { return }
        dualPaneVC.activePaneVC.calculateFolderSizes()
    }

    func canCalculateFolderSizes() -> Bool {
        !isEditingText && dualPaneVC.activePaneVC.canCalculateFolderSizes
    }
}
