import AppKit
import FmgrCore

@MainActor
final class RemoteCommandListener {
    private weak var session: SessionController?
    private weak var windowController: MainWindowController?
    private var observer: (any NSObjectProtocol)?

    init(session: SessionController, windowController: MainWindowController) {
        self.session = session
        self.windowController = windowController
        observer = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(RemoteCommand.notificationName),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let payload = notification.userInfo?["payload"] as? String,
                  let data = payload.data(using: .utf8),
                  let command = try? JSONDecoder().decode(RemoteCommand.self, from: data) else {
                return
            }
            MainActor.assumeIsolated {
                self?.handle(command)
            }
        }
    }

    func stop() {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
            self.observer = nil
        }
    }

    private func handle(_ command: RemoteCommand) {
        guard let session else { return }
        let kind: AgentActivityLED.Kind = command.action == .activityPing ? .read : .action
        windowController?.dualPaneVC.activePaneVC.pulseAgentActivity(kind: kind, summary: command.descriptionSummary)

        switch command.action {
        case .activityPing:
            break
        case .open:
            guard let path = command.path else { return }
            if command.split { windowController?.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path)) }
            else if command.newTab { session.openTab(path: path, in: session.activePaneSide) }
            else { session.navigate(to: path, in: session.activePaneSide) }
            if let selectPath = command.selectPath {
                session.setSelectedPath(selectPath, in: session.activePaneSide)
            }
            session.saveNow(); activateWindow()
        case .addBookmark:
            guard let path = command.path else { return }
            let added = session.addPinnedFolders([path])
            session.saveNow()
            windowController?.dualPaneVC.activePaneVC.showTransientStatus(
                added > 0 ? "Bookmarked \(DirectoryHistory.displayTitle(for: path))" : "Already bookmarked"
            )
        case .removeBookmark:
            guard let path = command.path, session.isFolderPinned(path) else { return }
            session.togglePinFolder(path); session.saveNow()
        case .reopen:
            _ = session.reopenClosedTab(); session.saveNow(); activateWindow()
        case .switchWorkspace:
            guard let idx = resolveWorkspace(command.workspaceQuery, in: session) else { return }
            session.selectWorkspace(id: session.snapshot.workspaces[idx].id)
            session.saveNow(); activateWindow()
        case .newWorkspace:
            guard let name = command.name else { return }
            _ = session.createWorkspace(name: name, badge: command.badge)
            session.saveNow(); activateWindow()
        case .renameWorkspace:
            guard let idx = resolveWorkspace(command.workspaceQuery, in: session), let newName = command.name else { return }
            session.renameWorkspace(id: session.snapshot.workspaces[idx].id, to: newName)
            session.saveNow()
        case .setWorkspaceBadge:
            guard let idx = resolveWorkspace(command.workspaceQuery, in: session) else { return }
            session.setWorkspaceBadge(id: session.snapshot.workspaces[idx].id, badge: command.badge)
            session.saveNow()
        case .deleteWorkspace:
            guard let idx = resolveWorkspace(command.workspaceQuery, in: session) else { return }
            _ = session.deleteWorkspace(id: session.snapshot.workspaces[idx].id)
            session.saveNow()
        case .closeTab:
            let pane = session.pane(for: session.activePaneSide)
            let targetID: UUID? = command.index.flatMap { pane.tabs.indices.contains($0 - 1) ? pane.tabs[$0 - 1].id : nil }
            if command.index == nil || targetID != nil { _ = session.closeTab(id: targetID, in: session.activePaneSide) }
            session.saveNow()
        case .pinTab:
            session.togglePinTab(); session.saveNow()
        case .resetTab:
            session.resetPinnedTab(); session.saveNow()
        }
    }

    private func resolveWorkspace(_ query: String?, in session: SessionController) -> Int? {
        guard let query else { return nil }
        return FmgrCLIRunner.findWorkspaceIndex(query: query, in: session.snapshot.workspaces)
    }

    private func activateWindow() {
        windowController?.showWindow(nil)
        windowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
