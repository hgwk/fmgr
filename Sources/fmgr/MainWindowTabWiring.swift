import AppKit
import FmgrCore

extension MainWindowController {
    func wireTabStripCallbacks() {
        tabStrip.onSelectTab = { [weak self] id in
            guard let self else { return }
            self.session.selectTab(id: id, in: self.session.activePaneSide)
        }
        tabStrip.onCloseTab = { [weak self] id in
            guard let self else { return }
            _ = self.session.closeTab(id: id, in: self.session.activePaneSide)
        }
        tabStrip.onResetPin = { [weak self] id in
            guard let self else { return }
            self.session.resetPinnedTab(id: id, in: self.session.activePaneSide)
        }
        tabStrip.onTogglePin = { [weak self] id in
            guard let self else { return }
            self.session.togglePinTab(id: id, in: self.session.activePaneSide)
        }
        tabStrip.onDuplicateTab = { [weak self] path in
            guard let self else { return }
            self.session.openTab(path: path, in: self.session.activePaneSide)
        }
        tabStrip.onOpenInOtherPane = { [weak self] path in
            self?.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path))
        }
        tabStrip.onCloseOtherTabs = { [weak self] id in
            guard let self else { return }
            self.session.closeOtherTabs(keeping: id, in: self.session.activePaneSide)
        }
        tabStrip.onReopenClosed = { [weak self] in _ = self?.session.reopenClosedTab() }
        tabStrip.onNewTab = { [weak self] in self?.newTabAction(nil) }
        tabStrip.onMoveTab = { [weak self] id, index in
            guard let self else { return }
            _ = self.session.moveTab(id: id, toIndex: index, in: self.session.activePaneSide)
        }
        tabStrip.onDropFilesToTab = { [weak self] sources, dest, action in
            self?.performExternalDrop(sources: sources, dest: dest, action: action)
        }
        tabStrip.workspaceButton.onSelectWorkspace = { [weak self] id in
            self?.session.selectWorkspace(id: id)
        }
        tabStrip.workspaceButton.onCreateWorkspace = { [weak self] in
            self?.promptNewWorkspace()
        }
        tabStrip.workspaceButton.onRenameWorkspace = { [weak self] id, name in
            self?.promptRenameWorkspace(id: id, currentName: name)
        }
        tabStrip.workspaceButton.onSetWorkspaceBadge = { [weak self] id, name, badge in
            self?.promptWorkspaceBadge(id: id, currentName: name, currentBadge: badge)
        }
        tabStrip.workspaceButton.onDeleteWorkspace = { [weak self] id, name in
            self?.confirmDeleteWorkspace(id: id, name: name)
        }
    }
}
