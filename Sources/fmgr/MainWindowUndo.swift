import AppKit
import FmgrCore

@MainActor
enum FileUndoRuntime {
    static var stack = FileUndoStack()
    static var pendingActions: [FileUndoAction] = []
    static var isBusy = false

    static func record(_ action: FileUndoAction) {
        if isBusy {
            pendingActions.append(action)
        } else {
            stack.push(action)
        }
    }
}

extension MainWindowController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(MainWindowController.undo(_:)) {
            if let title = FileUndoRuntime.stack.undoTitle {
                menuItem.title = "Undo \(title)"
                return !FileUndoRuntime.isBusy
            }
            menuItem.title = "Undo"
            return false
        }
        if menuItem.action == #selector(MainWindowController.redo(_:)) {
            if let title = FileUndoRuntime.stack.redoTitle {
                menuItem.title = "Redo \(title)"
                return !FileUndoRuntime.isBusy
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
            menuItem.state = CompareRuntime.isEnabled ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.toggleDifferencesOnlyAction(_:)) {
            menuItem.state = (CompareRuntime.isEnabled && CompareRuntime.differencesOnly) ? .on : .off
            return true
        }
        if menuItem.action == #selector(MainWindowController.syncCompareToOtherPaneAction(_:)) {
            return CompareRuntime.isEnabled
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
        guard !FileUndoRuntime.isBusy else { return }
        if isUndo && !FileUndoRuntime.stack.canUndo { return }
        if !isUndo && !FileUndoRuntime.stack.canRedo { return }

        FileUndoRuntime.isBusy = true
        let snapshot = FileUndoRuntime.stack
        Task.detached(priority: .userInitiated) {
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
            let updatedStack = working
            await MainActor.run { [weak self] in
                FileUndoRuntime.stack = updatedStack
                FileUndoRuntime.isBusy = false
                if !FileUndoRuntime.pendingActions.isEmpty {
                    let buffered = FileUndoRuntime.pendingActions
                    FileUndoRuntime.pendingActions.removeAll()
                    for action in buffered { FileUndoRuntime.stack.push(action) }
                }
                guard let self else { return }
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
}
