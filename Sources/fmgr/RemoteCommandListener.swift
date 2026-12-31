import AppKit
import FmgrCore

@MainActor
final class RemoteCommandListener {
    private weak var session: SessionController?
    private weak var windowController: MainWindowController?
    private var observer: (any NSObjectProtocol)?
    private var dropHistory = AgentDropHistory()
    private let inboxPopover = AgentInboxPopoverController()

    init(session: SessionController, windowController: MainWindowController) {
        self.session = session
        self.windowController = windowController
        inboxPopover.onSelectRecord = { [weak self] record in
            self?.jumpToRecord(record)
        }
        inboxPopover.onClear = { [weak self] in
            self?.dropHistory.clear()
        }
        let openInbox: (AgentActivityLED) -> Void = { [weak self] led in
            guard let self else { return }
            self.inboxPopover.toggle(relativeTo: led, records: self.dropHistory.records)
        }
        windowController.dualPaneVC.leftPaneVC.onActivityLEDClick = openInbox
        windowController.dualPaneVC.rightPaneVC.onActivityLEDClick = openInbox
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

        if let recordPath = command.selectPath ?? command.selectPaths?.first ?? command.path,
           command.action == .open || command.action == .selectPaths || command.action == .addBookmark || command.action == .removeBookmark {
            dropHistory.record(
                path: recordPath,
                sender: command.from,
                note: command.note,
                actionSummary: command.descriptionSummary
            )
            inboxPopover.update(records: dropHistory.records)
        }

        switch command.action {
        case .activityPing:
            break
        case .open:
            guard let path = command.path else { return }
            openFolder(path, for: command, in: session)
            if let selectPath = command.selectPath {
                session.setSelectedPath(selectPath, in: session.activePaneSide)
            }
            session.saveNow(); activateWindow()
        case .selectPaths:
            guard let folder = command.path, let paths = command.selectPaths, !paths.isEmpty else { return }
            openFolder(folder, for: command, in: session)
            windowController?.dualPaneVC.activePaneVC.reloadAndSelect(paths)
            session.saveNow(); activateWindow()
        case .addBookmark:
            guard let path = command.path else { return }
            let leaf = DirectoryHistory.displayTitle(for: path)
            var statusMessage: String
            var changed = false
            if let mark = command.mark {
                changed = session.addBookmark(path, mark: mark, color: command.color, resetColor: command.clearColor == true)
                statusMessage = changed ? "Marked \(leaf) •\(mark)" : "Already marked •\(mark)"
            } else if let section = command.section {
                changed = session.addBookmark(path, toSection: section)
                statusMessage = changed ? "Bookmarked \(leaf) in \(section)" : "Already in \(section)"
            } else {
                let added = session.addPinnedFolders([path])
                changed = added > 0
                statusMessage = changed ? "Bookmarked \(leaf)" : "Already bookmarked"
            }
            if command.label != nil || command.clearLabel == true {
                if session.setBookmarkLabel(command.clearLabel == true ? nil : command.label, for: path) {
                    changed = true
                    statusMessage = command.clearLabel == true ? "Cleared label for \(leaf)" : "Labeled \(leaf) as '\(command.label!)'"
                }
            }
            if changed { session.saveNow() }
            windowController?.dualPaneVC.activePaneVC.showTransientStatus(statusMessage)
        case .removeBookmark:
            guard let path = command.path else { return }
            if let mark = command.mark {
                if session.removeBookmark(path, withMark: mark) { session.saveNow() }
            } else if let section = command.section {
                if session.removeBookmark(path, fromSection: section) { session.saveNow() }
            } else if session.isFolderPinned(path) {
                session.togglePinFolder(path); session.saveNow()
            }
        case .addWorkspaceBookmark, .removeWorkspaceBookmark:
            changeWorkspaceBookmark(command, in: session)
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
        case .diff:
            guard let left = command.path, let right = command.secondaryPath else { return }
            session.setSplitEnabled(true)
            session.navigate(to: left, in: .left, syncsOtherPane: false)
            session.navigate(to: right, in: .right, syncsOtherPane: false)
            session.saveNow()
            windowController?.enableCompareMode()
            activateWindow()
        }
    }

    private func openFolder(_ path: String, for command: RemoteCommand, in session: SessionController) {
        if command.split { windowController?.dualPaneVC.openInOtherPane(url: URL(fileURLWithPath: path)) }
        else if command.newTab { session.openTab(path: path, in: session.activePaneSide) }
        else { session.navigate(to: path, in: session.activePaneSide, syncsOtherPane: false) }
    }

    /// `fmgr bm add|rm --ws`: another workspace's bookmarks. No workspace switch and no window raise;
    /// the inbox records only a real change, so a repeated sync stays quiet.
    private func changeWorkspaceBookmark(_ command: RemoteCommand, in session: SessionController) {
        guard let path = command.path, let id = session.workspaceID(forTarget: command.workspaceQuery) else { return }
        var changed: Bool
        if let mark = command.mark {
            changed = command.action == .addWorkspaceBookmark
                ? session.addBookmark(path, mark: mark, color: command.color, resetColor: command.clearColor == true, inWorkspace: id)
                : session.removeBookmark(path, withMark: mark, inWorkspace: id)
        } else if let section = command.section {
            changed = command.action == .addWorkspaceBookmark
                ? session.addBookmark(path, toSection: section, inWorkspace: id)
                : session.removeBookmark(path, fromSection: section, inWorkspace: id)
        } else {
            changed = command.action == .addWorkspaceBookmark
                ? session.addBookmark(path, toWorkspace: id)
                : session.removeBookmark(path, fromWorkspace: id)
        }
        if command.action == .addWorkspaceBookmark, (command.label != nil || command.clearLabel == true) {
            if session.setBookmarkLabel(command.clearLabel == true ? nil : command.label, for: path, inWorkspace: id) {
                changed = true
            }
        }
        guard changed else { return }
        session.saveNow()
        dropHistory.record(path: path, sender: command.from, note: command.note, actionSummary: command.descriptionSummary)
        inboxPopover.update(records: dropHistory.records)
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

    private func jumpToRecord(_ record: AgentDropRecord) {
        guard let session else { return }
        let normalized = DirectoryHistory.normalize(record.path)
        let fm = FileManager.default
        guard fm.fileExists(atPath: normalized) else {
            windowController?.dualPaneVC.activePaneVC.showTransientStatus("Path not found: \(record.displayName)")
            return
        }
        if LocalFileSystemEngine().directoryExists(at: URL(fileURLWithPath: normalized)) {
            session.openLocationFromShortcut(path: normalized, in: session.activePaneSide)
        } else {
            let parent = DirectoryHistory.parentPath(of: normalized) ?? "/"
            session.openLocationFromShortcut(path: parent, in: session.activePaneSide)
            session.setSelectedPath(normalized, in: session.activePaneSide)
        }
        activateWindow()
    }
}
