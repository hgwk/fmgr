import AppKit
import FmgrCore

extension PaneViewController {
    func reloadCurrentDirectory(force: Bool = false, fromWatcher: Bool = false) {
        guard let tab = session.activeTab(in: side) else { return }
        if !force && lastLoadedPath == tab.currentPath && lastLoadedShowHidden == tab.showHidden { return }
        if lastLoadedViewMode != tab.viewMode {
            // Each view keeps its own old selection; forget it so switching views cannot bring it back.
            listVC.selectionContext = nil; gridVC.selectionContext = nil; columnVC.selectionContext = nil
        }
        lastLoadedPath = tab.currentPath
        lastLoadedShowHidden = tab.showHidden
        lastLoadedViewMode = tab.viewMode
        lastLoadedFoldSidecars = session.isFoldingSidecars
        lastLoadedFoldOlderVersions = session.isFoldingOlderVersions; lastLoadedSort = (tab.sortKey, tab.sortAscending)
        lastReloadWasFromWatcher = fromWatcher
        loadError = nil

        if tab.viewMode == .column {
            columnVC.reload(context: SelectionContext(tab: tab), showHidden: tab.showHidden) { [weak self] in
                guard let self else { return nil }
                return self.session.activeTab(in: self.side)?.selectedPath
            }
            statusLabel.stringValue = DirectoryHistory.displayTitle(for: tab.currentPath)
            statusLabel.textColor = FmgrTheme.secondaryInk
            return
        }

        loadGeneration += 1
        let generation = loadGeneration
        let targetURL = URL(fileURLWithPath: tab.currentPath)
        let includeHidden = tab.showHidden, sortKey = tab.sortKey, ascending = tab.sortAscending
        let dirPath = tab.currentPath

        Task.detached(priority: .userInitiated) {
            do {
                let raw = try LocalFileSystemEngine().contents(of: targetURL, includeHidden: includeHidden)
                let sorted = FileEntry.sort(raw, key: sortKey, ascending: ascending)
                await MainActor.run { [weak self] in
                    guard let self, self.loadGeneration == generation else { return }
                    self.entries = sorted
                    self.loadError = nil
                    // Read now, not when loading began, so a selection made meanwhile is kept.
                    self.applyCurrentFilter(preferredSelection: self.session.activeTab(in: self.side)?.selectedPath, loadedFolder: dirPath)
                    self.applyRecentChanges(directory: dirPath, entries: sorted, fromWatcher: fromWatcher)
                    self.onEntriesLoaded?()
                    let selected = self.selectedEntries()
                    if !selected.isEmpty { self.onSelectionUpdated?(selected.map(\.url)) }
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, self.loadGeneration == generation else { return }
                    self.entries = []
                    self.displayedEntries = []
                    self.loadError = error.localizedDescription
                    self.findBar.updateCount(matched: 0, total: 0, hasQuery: self.isFiltering)
                    if tab.viewMode == .grid {
                        self.gridVC.update(entries: [], selection: .explicit(path: nil), emptyMessage: error.localizedDescription)
                    } else {
                        self.listVC.update(entries: [], sortKey: sortKey, ascending: ascending, selection: .explicit(path: nil), emptyMessage: error.localizedDescription)
                    }
                    self.statusLabel.stringValue = error.localizedDescription
                    self.statusLabel.textColor = .systemOrange
                }
            }
        }
    }

    func swapContentViewIfNeeded(_ mode: ViewMode) {
        let targetVC: NSViewController
        switch mode {
        case .list: targetVC = listVC
        case .column: targetVC = columnVC
        case .grid: targetVC = gridVC
        }
        if contentHost.subviews.first === targetVC.view { return }
        children.forEach { $0.removeFromParent() }
        contentHost.subviews.forEach { $0.removeFromSuperview() }
        addChild(targetVC)
        targetVC.view.translatesAutoresizingMaskIntoConstraints = false
        contentHost.addSubview(targetVC.view)
        NSLayoutConstraint.activate([
            targetVC.view.leadingAnchor.constraint(equalTo: contentHost.leadingAnchor),
            targetVC.view.trailingAnchor.constraint(equalTo: contentHost.trailingAnchor),
            targetVC.view.topAnchor.constraint(equalTo: contentHost.topAnchor),
            targetVC.view.bottomAnchor.constraint(equalTo: contentHost.bottomAnchor),
        ])
    }

    func updateStatusBar(entries: [FileEntry], selected: [FileEntry]) {
        if let loadError {
            statusLabel.stringValue = loadError; statusLabel.textColor = .systemOrange; return
        }
        statusLabel.textColor = FmgrTheme.secondaryInk
        let totalVisible = session.activeTab(in: side)?.viewMode == .column ? columnVC.activeColumnCount : entries.count
        if selected.isEmpty {
            if isFiltering {
                statusLabel.stringValue = "\(entries.count) of \(self.entries.count) items"
            } else {
                let totalFolded = foldedSidecarCount + foldedVersionCount
                let foldedNote = totalFolded > 0 ? " (\(totalFolded) folded)" : ""
                statusLabel.stringValue = "\(totalVisible) \(totalVisible == 1 ? "item" : "items")\(foldedNote)"
            }
        } else if selected.count == 1 {
            let item = selected[0]
            statusLabel.stringValue = item.size.map { "\(item.name) — \(sizeFormatter.string(fromByteCount: $0))" } ?? "\(item.name) — \(item.kind)"
        } else {
            let summary = SelectionSummary.from(entries: selected)
            let base = totalVisible >= selected.count
                ? "\(summary.totalCount) of \(totalVisible) items selected"
                : "\(summary.totalCount) items selected"
            statusLabel.stringValue = summary.fileCount > 0
                ? "\(base) — \(sizeFormatter.string(fromByteCount: summary.totalFileBytes))"
                : base
        }
    }

    func openEntries(_ items: [FileEntry]) {
        for item in items where item.isTraversableDirectory {
            session.navigate(to: item.path, in: side); return
        }
        for item in items { NSWorkspace.shared.open(item.url) }
    }
}
