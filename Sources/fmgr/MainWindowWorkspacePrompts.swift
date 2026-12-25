import AppKit
import FmgrCore

extension MainWindowController {
    func promptNewWorkspace() {
        let suggestion = "Workspace \(session.snapshot.workspaces.count + 1)"
        guard let result = WorkspaceBadgePrompt.promptForNewWorkspace(initialName: suggestion) else { return }
        session.createWorkspace(name: result.name, badge: result.badge)
    }

    func promptRenameWorkspace(id: UUID, currentName: String) {
        guard let name = FileActionPrompts.promptForText(
            window: window,
            title: "Rename Workspace",
            message: "Enter a new name for \"\(currentName)\".",
            initialValue: currentName,
            confirmTitle: "Rename"
        ) else { return }
        session.renameWorkspace(id: id, to: name)
    }

    func promptWorkspaceBadge(id: UUID, currentName: String, currentBadge: String?) {
        guard let chosen = WorkspaceBadgePrompt.promptForBadge(
            workspaceName: currentName,
            initialBadge: currentBadge
        ) else { return }
        session.setWorkspaceBadge(id: id, badge: chosen)
    }

    func promptNewBookmarkSection() {
        guard let title = FileActionPrompts.promptForText(
            window: window,
            title: "New Bookmark Section",
            message: "Group bookmarks under a flat section header in this workspace.",
            initialValue: "",
            confirmTitle: "Create"
        ) else { return }
        _ = session.createBookmarkSection(title: title)
    }

    func promptRenameBookmarkSection(currentTitle: String) {
        guard let title = FileActionPrompts.promptForText(
            window: window,
            title: "Rename Section",
            message: "Enter a new name for \"\(currentTitle)\".",
            initialValue: currentTitle,
            confirmTitle: "Rename"
        ) else { return }
        session.renameBookmarkSection(from: currentTitle, to: title)
    }

    func confirmDeleteBookmarkSection(title: String) {
        guard FileActionPrompts.confirm(
            title: "Delete Section \"\(title)\"?",
            message: "All bookmarks in this section will be moved back to ungrouped BOOKMARKS.",
            confirmTitle: "Delete Section",
            destructive: true
        ) else { return }
        session.deleteBookmarkSection(title: title)
    }

    func confirmDeleteWorkspace(id: UUID, name: String) {
        guard FileActionPrompts.confirm(
            title: "Delete Workspace \"\(name)\"?",
            message: "Its tabs and bookmarks will be removed from this session.",
            confirmTitle: "Delete",
            destructive: true
        ) else { return }
        session.deleteWorkspace(id: id)
    }

    func performExternalDrop(sources: [URL], dest: URL, action: DropAction) {
        let activePane = dualPaneVC.activePaneVC
        FileDropHandler.performDrop(
            sources: sources,
            destinationURL: dest,
            action: action,
            onRecordUndo: { [weak self] undoAction in self?.recordUndoAction(undoAction) },
            onStart: { msg in activePane.showTransientStatus(msg, autoClear: false) },
            onComplete: { [weak self] result in
                guard let self else { return }
                self.dualPaneVC.reloadAllVisiblePanes()
                switch result {
                case let .success(items):
                    self.dualPaneVC.activePaneVC.showTransientStatus(FileDropHandler.completionMessage(action: action, count: items.count))
                case let .failure(error):
                    FileActionPrompts.showError(title: action == .move ? "Move Failed" : "Copy Failed", message: error.localizedDescription)
                }
            }
        )
    }
}
