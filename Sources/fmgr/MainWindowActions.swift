import AppKit
import FmgrCore

extension MainWindowController {
    func wireCallbacks() {
        session.onChange = { [weak self] in self?.syncAll() }
        session.onSyncNavigationMismatch = { [weak self] side in
            self?.dualPaneVC.paneVC(for: side).showTransientStatus("Sync Navigation: no matching folder in this pane")
        }
        wireTabStripCallbacks()
        chromeBar.onToggleSidebar = { [weak self] in self?.toggleSidebarAction(nil) }
        chromeBar.onBack = { [weak self] in _ = self?.session.goBack() }
        chromeBar.onForward = { [weak self] in _ = self?.session.goForward() }
        chromeBar.backEntriesProvider = { [weak self] in self?.session.activeTab()?.history.backEntries ?? [] }
        chromeBar.forwardEntriesProvider = { [weak self] in self?.session.activeTab()?.history.forwardEntries ?? [] }
        chromeBar.onJumpHistoryIndex = { [weak self] idx in _ = self?.session.jumpTabHistory(to: idx) }
        chromeBar.onReload = { [weak self] in self?.reloadAction(nil) }
        chromeBar.onChangeViewMode = { [weak self] mode in self?.session.setViewMode(mode) }
        chromeBar.onToggleHidden = { [weak self] in self?.session.toggleShowHidden() }
        chromeBar.onToggleSplit = { [weak self] in self?.session.toggleSplit() }
        chromeBar.onToggleInspector = { [weak self] in self?.toggleInspectorAction(nil) }

        chromeBar.omnibox.onNavigate = { [weak self] path in guard let self else { return }; self.session.navigate(to: path, in: self.session.activePaneSide) }
        chromeBar.omnibox.onSubmitNonPath = { [weak self] query in self?.showQuickJump(initialQuery: query) }
        chromeBar.omnibox.onToggleBookmark = { [weak self] in self?.togglePinFolderAction(nil) }
        chromeBar.omnibox.onCancelEdit = { [weak self] in self?.dualPaneVC.activePaneVC.focusContent() }

        sidebarVC.onOpenFolder = { [weak self] path in guard let self else { return }; self.session.openLocationFromShortcut(path: path, in: self.session.activePaneSide) }
        sidebarVC.onOpenFolderNewTab = { [weak self] path in guard let self else { return }; self.session.openTab(path: path, in: self.session.activePaneSide) }
        sidebarVC.onOpenFolderOtherPane = { [weak self] path in self?.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path)) }
        sidebarVC.onOpenFile = { [weak self] path, newTab in self?.openURLWithSelection(URL(fileURLWithPath: path), destination: newTab ? .newTab : .activeTab) }
        sidebarVC.onQuickLook = { [weak self] urls in self?.quickLook.toggle(urls: urls) }
        sidebarVC.onDropFilesToFolder = { [weak self] sources, dest, action in self?.performExternalDrop(sources: sources, dest: dest, action: action) }
        sidebarVC.onBookmarksAdded = { [weak self] added in self?.dualPaneVC.activePaneVC.showTransientStatus(added > 0 ? "Bookmarked \(added) \(added == 1 ? "folder" : "folders")" : "Already bookmarked") }
        sidebarVC.onCreateBookmarkSection = { [weak self] in self?.promptNewBookmarkSection() }
        sidebarVC.onRenameBookmarkSection = { [weak self] title in self?.promptRenameBookmarkSection(currentTitle: title) }
        sidebarVC.onDeleteBookmarkSection = { [weak self] title in self?.confirmDeleteBookmarkSection(title: title) }

        dualPaneVC.onQuickLook = { [weak self] urls in self?.quickLook.toggle(urls: urls) }
        quickLook.onMoveSelection = { [weak self] delta in
            self?.dualPaneVC.activePaneVC.moveSelection(delta: delta)
        }
        dualPaneVC.onSelectionUpdated = { [weak self] urls in
            self?.quickLook.update(urls: urls)
            self?.updateInspector(explicitURLs: urls)
        }
        dualPaneVC.onRecordUndo = { [weak self] action in
            self?.recordUndoAction(action)
        }
        for pane in [dualPaneVC.leftPaneVC, dualPaneVC.rightPaneVC] {
            pane.onRecordUndo = { [weak self] action in
                self?.recordUndoAction(action)
            }
            pane.onSendToTerminalPane = { [weak self] urls in
                self?.presentTerminalPanePopover(for: urls)
            }
            pane.onOpenInTerminalSplit = { [weak self] url in
                self?.openDirectoryInTerminalSplit(url)
            }
        }
        inspectorVC.onQuickLook = { [weak self] urls in self?.quickLook.toggle(urls: urls) }
        inspectorVC.onReveal = { urls in NSWorkspace.shared.activateFileViewerSelecting(urls) }
        inspectorVC.onOpenInTerminal = { [weak self] urls in
            guard let self, let url = urls.first else { return }
            TerminalLauncher.openDirectory(url, preferredBundleID: self.session.preferredTerminalBundleID)
        }
        inspectorVC.onCopyPath = { urls in
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
        }
    }

    func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.window?.isKeyWindow == true else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "p" {
                self.quickJumpAction(nil); return nil
            }
            if flags == .command, let ch = event.charactersIgnoringModifiers, let digit = Int(ch), (1...9).contains(digit) {
                _ = self.session.selectTab(atIndex: digit - 1, in: self.session.activePaneSide, selectLast: digit == 9)
                return nil
            }
            if flags.isEmpty, event.keyCode == 49, !(self.window?.firstResponder is NSTextView) {
                if self.quickLook.isVisible { self.quickLook.close(); return nil }
                let urls = self.dualPaneVC.activePaneVC.selectedEntries().map(\.url)
                if !urls.isEmpty { self.quickLook.toggle(urls: urls); return nil }
            }
            if flags.isEmpty, event.keyCode == 53, !(self.window?.firstResponder is NSTextView), self.quickLook.isVisible {
                self.quickLook.close(); return nil
            }
            return event
        }
    }

    @objc func newWindowAction(_ sender: Any?) { onNewWindow?(self) }
    @objc func newTabAction(_ sender: Any?) { session.openTab(path: session.activeTab()?.currentPath ?? NSHomeDirectory(), in: session.activePaneSide) }
    @objc func closeTabAction(_ sender: Any?) { _ = session.closeTab() }
    @objc func reopenClosedTabAction(_ sender: Any?) { _ = session.reopenClosedTab() }
    @objc func togglePinTabAction(_ sender: Any?) { session.togglePinTab() }
    @objc func togglePinFolderAction(_ sender: Any?) { if let path = session.activeTab()?.currentPath { session.togglePinFolder(path) } }
    @objc func listViewAction(_ sender: Any?) { session.setViewMode(.list) }
    @objc func columnViewAction(_ sender: Any?) { session.setViewMode(.column) }
    @objc func gridViewAction(_ sender: Any?) { session.setViewMode(.grid) }
    @objc func setSortKeyAction(_ sender: NSMenuItem) {
        guard let key = SortMenuBuilder.sortKey(forTag: sender.tag),
              let tab = session.activeTab() else { return }
        session.setSort(key: key, ascending: tab.sortAscending)
    }
    @objc func setSortOrderAction(_ sender: NSMenuItem) {
        guard let tab = session.activeTab() else { return }
        session.setSort(key: tab.sortKey, ascending: sender.tag == 1)
    }
    @objc func toggleGroupByDateAction(_ sender: Any?) { session.toggleGroupByDate() }
    @objc func toggleSplitAction(_ sender: Any?) { session.toggleSplit() }
    @objc func toggleSidebarAction(_ sender: Any?) { session.toggleSidebar() }
    @objc func resetLayoutProportionsAction(_ sender: Any?) {
        applyDefaultPaneProportions(resetSplitRatio: true)
        dualPaneVC.activePaneVC.showTransientStatus("Layout proportions reset")
    }
    @objc func toggleInspectorAction(_ sender: Any?) {
        let nextVisible = inspectorSplitItem.isCollapsed
        inspectorSplitItem.isCollapsed = !nextVisible
        session.setInspectorVisible(nextVisible)
        dualPaneVC.setShowInlineColumnPreview(!nextVisible)
        if nextVisible { ensureWindowWideEnoughForLayout(); updateInspector() }
        syncAll()
    }
    @objc func toggleHiddenAction(_ sender: Any?) { session.toggleShowHidden() }
    @objc func reloadAction(_ sender: Any?) { dualPaneVC.activePaneVC.reloadDiscardingFolderSizes() }
    @objc func goBackAction(_ sender: Any?) { _ = session.goBack() }
    @objc func goForwardAction(_ sender: Any?) { _ = session.goForward() }
    @objc func goUpAction(_ sender: Any?) { _ = session.goUp() }
    @objc func focusOmniboxAction(_ sender: Any?) { chromeBar.omnibox.beginEditing() }
    @objc func focusLeftPaneAction(_ sender: Any?) { session.setActivePane(.left); dualPaneVC.leftPaneVC.focusContent() }
    @objc func focusRightPaneAction(_ sender: Any?) { session.setActivePane(.right); dualPaneVC.rightPaneVC.focusContent() }
    @objc func newFolderAction(_ sender: Any?) { dualPaneVC.activePaneVC.createNewFolder() }
    @objc func newFolderWithSelectionAction(_ sender: Any?) {
        guard canActOnSelection() else { return }
        dualPaneVC.activePaneVC.createFolderWithItems()
    }
    @objc func duplicateAction(_ sender: Any?) {
        guard canActOnSelection() else { return }
        dualPaneVC.activePaneVC.duplicateItems()
    }
    @objc func renameAction(_ sender: Any?) { dualPaneVC.activePaneVC.renameSelected() }
    @objc func trashAction(_ sender: Any?) { dualPaneVC.activePaneVC.trashSelected() }
    @objc func copyPathAction(_ sender: Any?) { dualPaneVC.activePaneVC.copyCurrentOrSelectedPaths() }
    @objc func copyRelativePathAction(_ sender: Any?) { dualPaneVC.activePaneVC.copyRelativePaths() }
    @objc func copyFilenamesAction(_ sender: Any?) { dualPaneVC.activePaneVC.copyFilenames() }
    @objc func openInTerminalAction(_ sender: Any?) { dualPaneVC.activePaneVC.openInTerminal() }
    @objc func openInTerminalSplitAction(_ sender: Any?) {
        let dir = dualPaneVC.activePaneVC.selectedURLsOrCurrentDirectory().first
            .map { LocalFileSystemEngine().directoryExists(at: $0) ? $0 : $0.deletingLastPathComponent() }
            ?? URL(fileURLWithPath: session.activeTab()?.currentPath ?? NSHomeDirectory())
        openDirectoryInTerminalSplit(dir)
    }
    @objc func sendToTerminalPaneAction(_ sender: Any?) {
        presentTerminalPanePopover(for: dualPaneVC.activePaneVC.selectedURLsOrCurrentDirectory())
    }
    private func presentTerminalPanePopover(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        let paneVC = dualPaneVC.activePaneVC
        Task { @MainActor [weak paneVC] in
            let panes = await Task.detached(priority: .userInitiated) {
                TerminalPaneBridge.listAllPanes()
            }.value
            guard let paneVC else { return }
            if panes.isEmpty {
                let payload = TerminalPaneBridge.formatPathsPayload(urls)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(payload, forType: .string)
                let noun = urls.count == 1 ? "path" : "paths"
                paneVC.showTransientStatus("Copied \(urls.count) \(noun) (no active rex/tmux panes)")
                return
            }
            let popover = TerminalPanePopoverController(urls: urls, preloadedPanes: panes) { [weak paneVC] msg in
                paneVC?.showTransientStatus(msg)
            }
            popover.present(relativeTo: paneVC.activityLED)
        }
    }
    private func openDirectoryInTerminalSplit(_ url: URL) {
        let dir = LocalFileSystemEngine().directoryExists(at: url) ? url : url.deletingLastPathComponent()
        let paneVC = dualPaneVC.activePaneVC
        guard let rexURL = TerminalPaneBridge.findRexBinary() else {
            paneVC.showTransientStatus("rex CLI not found")
            return
        }
        Task { @MainActor [weak paneVC] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try TerminalPaneBridge.openInRexSplit(directory: dir, rexURL: rexURL) }
            }.value
            switch result {
            case .success:
                paneVC?.showTransientStatus("Opened split in \(dir.lastPathComponent)")
            case let .failure(error):
                paneVC?.showTransientStatus("Terminal split failed: \(error.localizedDescription)", duration: 3.5)
            }
        }
    }
    @objc func revealInFinderAction(_ sender: Any?) { dualPaneVC.activePaneVC.revealInFinder() }
    @objc func showOriginalAction(_ sender: Any?) { dualPaneVC.activePaneVC.showOriginal() }
    @objc func openInOtherPaneAction(_ sender: Any?) { if let first = dualPaneVC.activePaneVC.selectedURLsOrCurrentDirectory().first { dualPaneVC.openInOtherPane(url: first) } }
    @objc func copyToOtherPaneAction(_ sender: Any?) {
        guard canTransferToOtherPane() else { return }
        dualPaneVC.copyToOtherPane(urls: dualPaneVC.activePaneVC.selectedEntries().map(\.url))
    }
    @objc func moveToOtherPaneAction(_ sender: Any?) {
        guard canTransferToOtherPane() else { return }
        dualPaneVC.moveToOtherPane(urls: dualPaneVC.activePaneVC.selectedEntries().map(\.url))
    }
    func canTransferToOtherPane() -> Bool {
        session.activeWorkspace.splitEnabled && canActOnSelection()
    }
    var isEditingText: Bool {
        window?.firstResponder is NSTextView || window?.firstResponder is NSTextField
    }
    /// False while typing in a text field, so a menu action never applies to files the user is not looking at.
    func canActOnSelection() -> Bool {
        !isEditingText && !dualPaneVC.activePaneVC.selectedEntries().isEmpty
    }
    @objc func previousTabAction(_ sender: Any?) { cycleActivePaneTab(delta: -1) }
    @objc func nextTabAction(_ sender: Any?) { cycleActivePaneTab(delta: 1) }
    private func cycleActivePaneTab(delta: Int) {
        let side = session.activePaneSide
        let pane = session.pane(for: side)
        guard let current = pane.activeTabIndex,
              let next = TabCycleCalculator.cycledIndex(current: current, count: pane.tabs.count, delta: delta) else { return }
        _ = session.selectTab(atIndex: next, in: side)
    }
    @objc func newWorkspaceAction(_ sender: Any?) { promptNewWorkspace() }
    @objc func switchWorkspaceByTag(_ sender: NSMenuItem) { _ = session.selectWorkspace(atIndex: sender.tag) }
    @objc func quickJumpAction(_ sender: Any?) { showQuickJump(initialQuery: "") }
    @objc func showCommandPalette(_ sender: Any?) { CommandPaletteController.toggle(relativeTo: window) }
    @objc func findAction(_ sender: Any?) { dualPaneVC.activePaneVC.presentFindBar() }
    @objc func subtreeSearchAction(_ sender: Any?) {
        guard let hostWindow = window else { return }
        let scopePath = session.activeTab()?.currentPath ?? NSHomeDirectory()
        let panel = SubtreeSearchPanelController(
            scopeURL: URL(fileURLWithPath: scopePath),
            onOpen: { [weak self] url, destination in
                self?.openURLWithSelection(url, destination: destination)
            },
            onQuickLook: { [weak self] urls in self?.quickLook.toggle(urls: urls) }
        )
        panel.present(over: hostWindow)
    }

    func openURLWithSelection(_ url: URL, destination: QuickJumpPanelController.OpenDestination) {
        let isDirectory = LocalFileSystemEngine().directoryExists(at: url)
        let folderPath = isDirectory ? url.path : url.deletingLastPathComponent().path
        let targetSide: PaneSide
        switch destination {
        case .activeTab:
            targetSide = session.activePaneSide
            session.openLocationFromShortcut(path: folderPath, in: targetSide)
        case .newTab:
            targetSide = session.activePaneSide
            session.openTab(path: folderPath, in: targetSide)
        case .otherPane:
            targetSide = session.activePaneSide.other
            dualPaneVC.openInOtherPane(url: url)
        }
        if !isDirectory {
            session.setSelectedPath(url.path, in: targetSide)
        }
        dualPaneVC.activePaneVC.focusContent()
    }
    @objc func showHistoryAction(_ sender: Any?) {
        guard let hostWindow = window else { return }
        let panel = HistoryPanelController(session: session) { [weak self] path, destination in
            guard let self else { return }
            switch destination {
            case .activeTab: self.session.openLocationFromShortcut(path: path, in: self.session.activePaneSide)
            case .newTab: self.session.openTab(path: path, in: self.session.activePaneSide)
            case .otherPane: self.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path))
            }
            self.dualPaneVC.activePaneVC.focusContent()
        }
        panel.present(over: hostWindow)
    }
    @objc func goToFolderAction(_ sender: Any?) { let base = session.activeTab()?.currentPath ?? "/"; showQuickJump(initialQuery: base == "/" ? "/" : base + "/") }

    func showQuickJump(initialQuery: String) {
        quickJump.present(relativeTo: window, initialQuery: initialQuery) { [weak self] path, destination in
            guard let self else { return }
            switch destination {
            case .activeTab: self.session.openLocationFromShortcut(path: path, in: self.session.activePaneSide)
            case .newTab: self.session.openTab(path: path, in: self.session.activePaneSide)
            case .otherPane: self.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path))
            }
            self.dualPaneVC.activePaneVC.focusContent()
        }
    }
}
