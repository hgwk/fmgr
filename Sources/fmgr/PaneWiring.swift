import AppKit
import FmgrCore

extension PaneViewController {
    func buildMenu(for targets: [FileEntry]) -> NSMenu {
        let activeTab = session.activeTab(in: side)
        let currentPath = activeTab?.currentPath ?? NSHomeDirectory()
        let openInTerminalSplit: (@MainActor () -> Void)?
        if TerminalPaneBridge.findRexBinary() != nil {
            openInTerminalSplit = { [weak self] in
                let target = targets.first?.url ?? URL(fileURLWithPath: currentPath)
                self?.onOpenInTerminalSplit?(target)
            }
        } else {
            openInTerminalSplit = nil
        }
        let sendToTerminalPane: @MainActor () -> Void = { [weak self] in
            let urls = targets.isEmpty ? [URL(fileURLWithPath: currentPath)] : targets.map(\.url)
            self?.onSendToTerminalPane?(urls)
        }
        let showOriginal: @MainActor () -> Void = { [weak self] in self?.showOriginal(targets) }
        let extractHere: @MainActor () -> Void = { [weak self] in self?.extractArchive(targets) }
        return ContextMenuBuilder.entryMenu(.init(
            entries: targets,
            isFolderPinned: { [weak self] path in self?.session.isFolderPinned(path) ?? false },
            canPasteFiles: ClipboardFileTransfer.hasFileURLs(),
            open: { [weak self] in self?.openEntries(targets) },
            quickLook: { [weak self] in self?.onQuickLook?(targets.map(\.url)) },
            downloadCloudItems: { [weak self] in self?.downloadCloudEntries(targets) },
            exportWebCopies: { [weak self] in self?.exportWebCopies(targets) },
            openInNewTab: { [weak self] entry in
                guard let self else { return }
                self.session.openTab(path: entry.path, in: self.side)
            },
            openInOtherPane: { [weak self] entry in self?.onOpenInOtherPane?(entry.url) },
            copyFiles: { [weak self] in self?.copySelectedFiles(targets) },
            pasteFiles: { [weak self] in self?.pasteFilesFromClipboard(move: false) },
            moveFilesHere: { [weak self] in self?.pasteFilesFromClipboard(move: true) },
            copyToOtherPane: { [weak self] in self?.onCopyToOtherPane?(targets.map(\.url)) },
            moveToOtherPane: { [weak self] in self?.onMoveToOtherPane?(targets.map(\.url)) },
            addToStash: { [weak self] in
                guard let self else { return }
                let urls = targets.isEmpty ? [URL(fileURLWithPath: currentPath)] : targets.map(\.url)
                self.onAddToStash?(urls)
            },
            duplicate: { [weak self] in self?.duplicateItems(targets) },
            newFolderWithSelection: { [weak self] in self?.createFolderWithItems(targets) },
            compress: { [weak self] in self?.compressItems(targets) },
            extractHere: canExtractArchive(targets) ? extractHere : nil,
            rename: { [weak self] in self?.renameSelected() },
            trash: { [weak self] in self?.trashSelected() },
            setTag: { [weak self] color, isOn in self?.setTag(color, on: isOn, for: targets) },
            clearTags: { [weak self] in self?.clearTags(of: targets) },
            togglePinFolder: { [weak self] path in self?.session.togglePinFolder(path) },
            copyPath: { [weak self] in self?.copyCurrentOrSelectedPaths(targets) },
            copyRelativePath: { [weak self] in self?.copyRelativePaths(targets) },
            copyFilenames: { [weak self] in self?.copyFilenames(targets) },
            copyAgentPaths: { [weak self] in self?.copyAgentPaths(targets) },
            openInTerminal: { [weak self] in self?.openInTerminal(targets) },
            openInTerminalSplit: openInTerminalSplit,
            sendToTerminalPane: sendToTerminalPane,
            revealInFinder: { [weak self] in self?.revealInFinder(targets) },
            showOriginal: canShowOriginal(targets) ? showOriginal : nil,
            newFolder: { [weak self] in self?.createNewFolder() },
            reload: { [weak self] in self?.reloadDiscardingFolderSizes() },
            isShowingHidden: activeTab?.showHidden ?? false,
            toggleHidden: { [weak self] in
                guard let self else { return }
                self.session.toggleShowHidden(in: self.side)
            },
            sortKey: activeTab?.sortKey ?? .name,
            sortAscending: activeTab?.sortAscending ?? true,
            isGroupedByDate: activeTab?.isGroupedByDate ?? false,
            onSortChange: { [weak self] key, ascending in
                guard let self else { return }
                self.session.setSort(key: key, ascending: ascending, in: self.side)
            },
            onToggleGroupByDate: { [weak self] in
                guard let self else { return }
                self.session.toggleGroupByDate(in: self.side)
            },
            currentDirectoryPath: currentPath
        ))
    }

    func moveSelection(delta: Int) {
        guard let tab = session.activeTab(in: side) else { return }
        switch tab.viewMode {
        case .list: listVC.moveSelection(delta: delta)
        case .column: columnVC.moveSelection(delta: delta)
        case .grid: gridVC.moveSelection(delta: delta)
        }
    }

    func wireCallbacks() {
        findBar.onQueryChange = { [weak self] query in
            self?.handleFindQueryChange(query)
        }
        findBar.onMoveSelection = { [weak self] delta in
            self?.moveSelection(delta: delta)
        }
        findBar.onOpenSelected = { [weak self] in
            guard let self, let tab = self.session.activeTab(in: self.side) else { return }
            switch tab.viewMode {
            case .list: self.listVC.openSelected()
            case .column: self.columnVC.openSelected()
            case .grid: self.gridVC.openSelected()
            }
        }
        findBar.onDismiss = { [weak self] in
            self?.dismissFindBar(focusList: true)
        }
        listVC.onActivatePane = { [weak self] in guard let self else { return }; self.onActivatePane?(self.side) }
        listVC.onSelectionChange = { [weak self] selected in
            guard let self else { return }
            self.session.setSelectedPath(selected.first?.path, in: self.side)
            self.updateStatusBar(entries: self.displayedEntries, selected: selected)
            self.onSelectionUpdated?(selected.map(\.url))
        }
        listVC.onOpenEntries = { [weak self] items in self?.openEntries(items) }
        listVC.onSortChange = { [weak self] key, asc in
            guard let self else { return }
            self.session.setSort(key: key, ascending: asc, in: self.side)
        }
        listVC.onDropFiles = { [weak self] sources, destination, action in
            self?.performFileDrop(sources: sources, destination: destination, action: action)
        }
        listVC.onToggleVersionStack = { [weak self] entry in self?.toggleVersionStack(for: entry) }
        listVC.onEscape = { [weak self] in self?.handleEscapeKey() ?? false }
        listVC.folderSizeProvider = { [weak self] entry in self?.folderSizes.cell(for: entry.path) }
        listVC.contextMenuProvider = { [weak self] targets in self?.buildMenu(for: targets) ?? NSMenu() }

        gridVC.onActivatePane = { [weak self] in guard let self else { return }; self.onActivatePane?(self.side) }
        gridVC.onSelectionChange = { [weak self] selected in
            guard let self else { return }
            self.session.setSelectedPath(selected.first?.path, in: self.side)
            self.updateStatusBar(entries: self.displayedEntries, selected: selected)
            self.onSelectionUpdated?(selected.map(\.url))
        }
        gridVC.onOpenEntries = { [weak self] items in self?.openEntries(items) }
        gridVC.onDropFiles = { [weak self] sources, destination, action in
            self?.performFileDrop(sources: sources, destination: destination, action: action)
        }
        gridVC.onToggleVersionStack = { [weak self] entry in self?.toggleVersionStack(for: entry) }
        gridVC.onEscape = { [weak self] in self?.handleEscapeKey() ?? false }
        gridVC.contextMenuProvider = { [weak self] targets in self?.buildMenu(for: targets) ?? NSMenu() }

        columnVC.onActivatePane = { [weak self] in guard let self else { return }; self.onActivatePane?(self.side) }
        columnVC.onNavigate = { [weak self] path in
            guard let self else { return }
            self.session.navigate(to: path, in: self.side)
        }
        columnVC.onSelectionChange = { [weak self] selected in
            guard let self else { return }
            self.session.setSelectedPath(selected.first?.path, in: self.side)
            self.updateStatusBar(entries: [], selected: selected)
            self.onSelectionUpdated?(selected.map(\.url))
        }
        columnVC.onOpenEntries = { [weak self] items in self?.openEntries(items) }
        columnVC.onQuickLook = { [weak self] entry in self?.onQuickLook?([entry.url]) }
        columnVC.onReveal = { entry in NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
        columnVC.onActiveColumnLoaded = { [weak self] matched, total, error in
            guard let self else { return }
            self.loadError = error
            if error == nil, let tab = self.session.activeTab(in: self.side) {
                self.foldedSidecarCount = self.session.isFoldingSidecars
                    ? SidecarAndLockFilter.hiddenSidecarCount(in: self.columnVC.activeColumnAllEntries)
                    : 0
                self.foldedVersionCount = self.columnVC.activeFoldedVersionCount
                self.applyRecentChanges(
                    directory: tab.currentPath,
                    entries: self.columnVC.activeColumnAllEntries,
                    fromWatcher: self.lastReloadWasFromWatcher
                )
                self.onEntriesLoaded?()
            }
            self.findBar.updateCount(matched: matched, total: total, hasQuery: self.isFiltering)
            let selected = self.columnVC.selectedEntries()
            if let error {
                self.statusLabel.stringValue = error
                self.statusLabel.textColor = .systemOrange
            } else if !selected.isEmpty {
                self.updateStatusBar(entries: [], selected: selected)
                self.onSelectionUpdated?(selected.map(\.url))
            } else if self.isFiltering {
                self.statusLabel.stringValue = "\(matched) of \(total) items"
                self.statusLabel.textColor = FmgrTheme.secondaryInk
            } else {
                let totalFolded = self.foldedSidecarCount + self.foldedVersionCount
                let foldedNote = totalFolded > 0 ? " (\(totalFolded) folded)" : ""
                self.statusLabel.stringValue = "\(matched) \(matched == 1 ? "item" : "items")\(foldedNote)"
                self.statusLabel.textColor = FmgrTheme.secondaryInk
            }
        }
        columnVC.onEscape = { [weak self] in self?.handleEscapeKey() ?? false }
        columnVC.onDropFiles = { [weak self] sources, destination, action in
            self?.performFileDrop(sources: sources, destination: destination, action: action)
        }
        columnVC.onToggleVersionStack = { [weak self] entry in self?.toggleVersionStack(for: entry) }
        columnVC.contextMenuProvider = { [weak self] targets in self?.buildMenu(for: targets) ?? NSMenu() }
    }

    private func exportWebCopies(_ targets: [FileEntry]) {
        let urls = targets.filter {
            !$0.isTraversableDirectory && $0.cloudStatus != .cloudOnly && ImageWebExporter.isSupportedImage($0.url)
        }.map(\.url)
        guard !urls.isEmpty else { return }
        showTransientStatus("Saving \(urls.count) web \(urls.count == 1 ? "copy" : "copies")…", autoClear: false)
        FileTransferCenter.shared.runUncancellable { () -> ([URL], Error?) in
            var saved: [URL] = []
            var firstError: Error?
            for url in urls {
                do { saved.append(try ImageWebExporter.exportWebCopy(from: url)) }
                catch { if firstError == nil { firstError = error } }
            }
            return (saved, firstError)
        } onFinish: { [weak self] outcome in
            guard let self else { return }
            if outcome.0.count == 1, let single = outcome.0.first {
                self.session.setSelectedPath(single.path, in: self.side)
            }
            self.onFilesChanged?()
            if let error = outcome.1 {
                self.showTransientStatus("Saved \(outcome.0.count); error: \(error.localizedDescription)", duration: 3.5)
            } else if outcome.0.count == 1, let single = outcome.0.first {
                self.showTransientStatus("Saved \(single.lastPathComponent)")
            } else {
                self.showTransientStatus("Saved \(outcome.0.count) web copies")
            }
        }
    }

    private func downloadCloudEntries(_ targets: [FileEntry]) {
        let urls = targets.filter { $0.cloudStatus == .cloudOnly }.map(\.url)
        guard !urls.isEmpty else { return }
        showTransientStatus("Downloading \(urls.count) \(urls.count == 1 ? "item" : "items")…", autoClear: false)
        Task.detached(priority: .userInitiated) {
            var firstError: Error?
            for url in urls {
                do { try CloudItemStatus.startDownload(at: url) }
                catch { if firstError == nil { firstError = error } }
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let firstError {
                    self.statusLabel.stringValue = "Download failed: \(firstError.localizedDescription)"
                    self.statusLabel.textColor = .systemOrange
                } else {
                    self.reloadCurrentDirectory(force: true)
                    self.showTransientStatus("Requested download for \(urls.count) \(urls.count == 1 ? "item" : "items")")
                }
            }
        }
    }

    private func performFileDrop(sources: [URL], destination: URL, action: DropAction) {
        FileDropHandler.performDrop(
            sources: sources,
            destinationURL: destination,
            action: action,
            onRecordUndo: { [weak self] undoAction in self?.onRecordUndo?(undoAction) },
            onStart: { [weak self] msg in self?.showTransientStatus(msg, autoClear: false) },
            onComplete: { [weak self] result in
                guard let self else { return }
                switch result {
                case let .success(items):
                    if let first = items.first,
                       DirectoryHistory.normalize(destination.path) == self.session.activeTab(in: self.side)?.currentPath {
                        self.session.setSelectedPath(first.path, in: self.side)
                    }
                    self.onFilesChanged?()
                    self.showTransientStatus(FileDropHandler.completionMessage(action: action, count: items.count))
                case let .failure(error):
                    self.onFilesChanged?()
                    FileActionPrompts.showError(title: action == .move ? "Move Failed" : "Copy Failed", message: error.localizedDescription)
                }
            }
        )
    }
}
