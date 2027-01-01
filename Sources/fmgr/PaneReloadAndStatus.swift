import AppKit
import FmgrCore

extension PaneViewController {
    func reloadCurrentDirectory(force: Bool = false, fromWatcher: Bool = false) {
        guard let tab = session.activeTab(in: side) else { return }
        if !force && lastLoadedPath == tab.currentPath && lastLoadedShowHidden == tab.showHidden { return }
        // An automatic reload waits for the running one; any other reload replaces it.
        guard let flight = fromWatcher ? reloadFlight.beginIfIdle() : reloadFlight.begin() else { return }
        defer { followUp(on: loadTask, flight: flight) }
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
        // An automatic reload keeps the shown status and error until its result replaces them.
        if !fromWatcher { loadError = nil }
        loadTask?.cancel()

        if tab.viewMode == .column {
            loadTask = columnVC.reload(
                context: SelectionContext(tab: tab), showHidden: tab.showHidden, skipsUnchanged: fromWatcher
            ) { [weak self] in
                guard let self else { return (nil, []) }
                return (self.session.activeTab(in: self.side)?.selectedPath, self.session.restoredSelection(in: self.side))
            }
            if !fromWatcher {
                statusLabel.stringValue = DirectoryHistory.displayTitle(for: tab.currentPath)
                statusLabel.textColor = FmgrTheme.secondaryInk
            }
            return
        }

        loadGeneration += 1
        let generation = loadGeneration
        let targetURL = URL(fileURLWithPath: tab.currentPath)
        let includeHidden = tab.showHidden, sortKey = tab.sortKey, ascending = tab.sortAscending
        let dirPath = tab.currentPath
        let knownTags = FinderTagLoader.knownTags(in: entries)

        loadTask = Task.detached(priority: .userInitiated) {
            do {
                let raw = try LocalFileSystemEngine().contents(of: targetURL, includeHidden: includeHidden)
                let (sorted, tagsAreComplete) = FinderTagLoader.loadQuickly(
                    FileEntry.sort(raw, key: sortKey, ascending: ascending), in: targetURL, known: knownTags
                )
                await MainActor.run { [weak self] in
                    guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
                    self.folderSizes.keepUnchanged(in: sorted)
                    let sizes = self.folderSizes.sortBytes
                    // Read now, not when loading began, so a selection or sort order chosen meanwhile is kept.
                    let current = self.session.activeTab(in: self.side) ?? tab
                    let isSorted = sizes.isEmpty && current.sortKey == sortKey && current.sortAscending == ascending
                    let loaded = isSorted ? sorted
                        : FileEntry.sort(sorted, key: current.sortKey, ascending: current.sortAscending, folderSizes: sizes)
                    self.loadError = nil
                    // Redrawing would interrupt a drag selection, so leave an unchanged folder alone.
                    if !fromWatcher || loaded != self.entries || !self.isShowing(current) {
                        self.entries = loaded
                        self.applyCurrentFilter(preferredSelection: current.selectedPath, loadedFolder: dirPath)
                    }
                    self.applyRecentChanges(directory: dirPath, entries: sorted, fromWatcher: fromWatcher)
                    self.onEntriesLoaded?()
                    let selected = self.selectedEntries()
                    if !selected.isEmpty { self.onSelectionUpdated?(selected.map(\.url)) }
                }
                guard !tagsAreComplete, let tagged = FinderTagLoader.loadAll(sorted), tagged != sorted else { return }
                let tags = FinderTagLoader.knownTags(in: tagged)
                await MainActor.run { [weak self] in
                    guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
                    // The user may have changed the sort order meanwhile, so only the tags are taken over.
                    self.entries = self.entries.map { $0.withTags(tags[$0.path] ?? []) }
                    self.applyCurrentFilter()
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
                    self.entries = []
                    self.displayedEntries = []
                    self.loadError = error.localizedDescription
                    // The emptied view no longer shows the folder it was loaded for.
                    self.listVC.selectionContext = nil; self.gridVC.selectionContext = nil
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

    /// Reloads after a change on disk. Waits while the mouse button is down, because a redraw ends a drag selection.
    func reloadAfterChange() {
        guard heldReload == nil else { return }
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            reloadCurrentDirectory(force: true, fromWatcher: true)
            return
        }
        heldReload = Task { [weak self] in
            while NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .milliseconds(100)) }
            self?.heldReload = nil
            self?.reloadAfterChange()
        }
    }

    private func followUp(on task: Task<Void, Never>?, flight: Int) {
        Task { [weak self] in
            await task?.value
            if self?.reloadFlight.finish(flight) == true { self?.reloadAfterChange() }
        }
    }

    private func isShowing(_ tab: TabState) -> Bool {
        let shown = tab.viewMode == .grid ? gridVC.selectionContext : listVC.selectionContext
        return SelectionContext(tab: tab).isSameFolder(as: shown)
    }

    /// Selection to remember when `tab` leaves its folder; `nil` while that folder is not what the view shows.
    func liveSelection(for tab: TabState) -> [String]? {
        let shown: SelectionContext?, selected: [FileEntry]
        switch tab.viewMode {
        case .list: (shown, selected) = (listVC.selectionContext, listVC.selectedEntries())
        case .grid: (shown, selected) = (gridVC.selectionContext, gridVC.selectedEntries())
        case .column: (shown, selected) = (columnVC.selectionContext, columnVC.activeColumnSelectedEntries())
        }
        guard loadError == nil, SelectionContext(tab: tab).isSameFolder(as: shown) else { return nil }
        return selected.map(\.path)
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
