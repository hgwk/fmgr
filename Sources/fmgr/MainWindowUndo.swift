import AppKit
import FmgrCore

extension MainWindowController: NSMenuItemValidation {
    func loadPersistedTrashUndo(store: FileUndoHistoryStore) {
        runtimeState.undoHistoryStore = store
        for action in store.load() {
            runtimeState.undoStack.push(action)
        }
    }

    func recordUndoAction(_ action: FileUndoAction) {
        if runtimeState.isUndoBusy {
            runtimeState.pendingUndoActions.append(action)
        } else {
            runtimeState.undoStack.push(action)
            if case .trash = action {
                persistTrashUndo()
            }
        }
    }

    private func persistTrashUndo() {
        guard let store = runtimeState.undoHistoryStore else { return }
        try? store.save(from: runtimeState.undoStack)
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(MainWindowController.undo(_:)) {
            if let title = runtimeState.undoStack.undoTitle {
                menuItem.title = "Undo \(title)"
                return !runtimeState.isUndoBusy
            }
            menuItem.title = "Undo"
            return false
        }
        if menuItem.action == #selector(MainWindowController.redo(_:)) {
            if let title = runtimeState.undoStack.redoTitle {
                menuItem.title = "Redo \(title)"
                return !runtimeState.isUndoBusy
            }
            menuItem.title = "Redo"
            return false
        }
        if menuItem.action == #selector(MainWindowController.toggleFoldSidecarsAction(_:)) {
            menuItem.state = session.isFoldingSidecars ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.toggleFoldOlderVersionsAction(_:)) {
            menuItem.state = session.isFoldingOlderVersions ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.toggleCompareModeAction(_:)) {
            menuItem.state = runtimeState.isCompareEnabled ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.toggleDifferencesOnlyAction(_:)) {
            menuItem.state = (runtimeState.isCompareEnabled && runtimeState.compareDifferencesOnly) ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.toggleRecursiveCompareAction(_:)) {
            menuItem.state = (runtimeState.isCompareEnabled && runtimeState.compareRecursive) ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.syncCompareToOtherPaneAction(_:)) {
            return runtimeState.isCompareEnabled && !runtimeState.compareRecursive
        }
        if menuItem.action == #selector(MainWindowController.copyRelativePathAction(_:))
            || menuItem.action == #selector(MainWindowController.copyFilenamesAction(_:)) {
            return !dualPaneVC.activePaneVC.selectedEntries().isEmpty
        }
        if menuItem.action == #selector(MainWindowController.showOriginalAction(_:)) {
            return dualPaneVC.activePaneVC.canShowOriginal()
        }
        if menuItem.action == #selector(MainWindowController.setSortKeyAction(_:)) {
            guard let key = SortMenuBuilder.sortKey(forTag: menuItem.tag),
                  let tab = session.activeTab() else {
                menuItem.state = .off
                return false
            }
            menuItem.state = (tab.sortKey == key) ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.setSortOrderAction(_:)) {
            guard let tab = session.activeTab() else {
                menuItem.state = .off
                return false
            }
            menuItem.state = (tab.sortAscending == (menuItem.tag == 1)) ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.toggleGroupByDateAction(_:)) {
            guard let tab = session.activeTab() else {
                menuItem.state = .off
                return false
            }
            menuItem.state = tab.isGroupedByDate ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.duplicateAction(_:))
            || menuItem.action == #selector(MainWindowController.newFolderWithSelectionAction(_:))
            || menuItem.action == #selector(MainWindowController.compressAction(_:))
            || menuItem.action == #selector(MainWindowController.shareAction(_:)) {
            return canActOnSelection()
        }
        if menuItem.action == #selector(MainWindowController.toggleFinderTagAction(_:))
            || menuItem.action == #selector(MainWindowController.clearFinderTagsAction(_:)) {
            return validateFinderTagItem(menuItem)
        }
        if menuItem.action == #selector(MainWindowController.toggleSyncNavigationAction(_:)) {
            return validateSyncNavigationItem(menuItem)
        }
        if menuItem.action == #selector(MainWindowController.calculateFolderSizesAction(_:)) {
            return canCalculateFolderSizes()
        }
        if menuItem.action == #selector(MainWindowController.extractHereAction(_:)) {
            return canActOnSelection() && dualPaneVC.activePaneVC.canExtractArchive()
        }
        if menuItem.action == #selector(MainWindowController.copyToOtherPaneAction(_:))
            || menuItem.action == #selector(MainWindowController.moveToOtherPaneAction(_:)) {
            return canTransferToOtherPane()
        }
        if menuItem.action == #selector(MainWindowController.previousTabAction(_:))
            || menuItem.action == #selector(MainWindowController.nextTabAction(_:)) {
            return session.pane(for: session.activePaneSide).tabs.count > 1
        }
        return true
    }

    @objc func undo(_ sender: Any?) {
        runUndoRedo(isUndo: true)
    }

    @objc func redo(_ sender: Any?) {
        runUndoRedo(isUndo: false)
    }

    private func runUndoRedo(isUndo: Bool) {
        guard !runtimeState.isUndoBusy else { return }
        if isUndo && !runtimeState.undoStack.canUndo { return }
        if !isUndo && !runtimeState.undoStack.canRedo { return }

        runtimeState.isUndoBusy = true
        let snapshot = runtimeState.undoStack
        FileTransferCenter.shared.runUncancellable { () -> (FileUndoStack, Result<FileUndoAction, Error>) in
            var working = snapshot
            let result: Result<FileUndoAction, Error>
            do {
                let executor = LocalFileUndoExecutor()
                let action = isUndo
                    ? try working.undo(using: executor)
                    : try working.redo(using: executor)
                result = .success(action)
            } catch {
                result = .failure(error)
            }
            return (working, result)
        } onFinish: { [weak self] outcome in
            let (updatedStack, result) = outcome
            guard let self else { return }
            self.runtimeState.undoStack = updatedStack
            self.runtimeState.isUndoBusy = false
            let hadPendingTrash = self.runtimeState.pendingUndoActions.contains {
                if case .trash = $0 { return true }
                return false
            }
            if !self.runtimeState.pendingUndoActions.isEmpty {
                let buffered = self.runtimeState.pendingUndoActions
                self.runtimeState.pendingUndoActions.removeAll()
                for action in buffered { self.runtimeState.undoStack.push(action) }
            }
            if case let .success(action) = result, case .trash = action {
                self.persistTrashUndo()
            } else if hadPendingTrash {
                self.persistTrashUndo()
            }
            self.dualPaneVC.reloadAllVisiblePanes()
            switch result {
            case let .success(action):
                let verb = isUndo ? "Undid" : "Redid"
                self.dualPaneVC.activePaneVC.showTransientStatus("\(verb) \(action.menuTitle)")
            case let .failure(error):
                self.dualPaneVC.activePaneVC.showTransientStatus(error.localizedDescription, duration: 3.5)
            }
        }
    }
}
