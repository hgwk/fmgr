import Darwin
import Foundation

/// Pure Foundation offline session mutations used only when the `fmgr` GUI is not running.
enum FmgrCLIOfflineActions {
    /// Holds `<session>.lock` across one load-modify-save so concurrent offline commands cannot drop each
    /// other's edits. The lock file is kept: deleting it would let two processes lock different files.
    static func withSessionLock<T>(
        _ store: SessionStore,
        timeoutSeconds: TimeInterval = 5,
        _ body: () throws -> T
    ) throws -> T {
        let lockPath = store.fileURL.path + ".lock"
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = Darwin.open(lockPath, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            throw FmgrCLIError.invalidArguments("Cannot open session lock \(lockPath): \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let code = errno
            guard code == EWOULDBLOCK || code == EINTR else {
                throw FmgrCLIError.invalidArguments("Cannot lock session \(lockPath): \(String(cString: strerror(code)))")
            }
            guard Date() < deadline else {
                throw FmgrCLIError.invalidArguments("Session is busy: another fmgr command holds \(lockPath)")
            }
            usleep(10_000)
        }
        return try body()
    }

    static func open(path: String, selectPath: String?, newTab: Bool, split: Bool, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        let side: PaneSide = split ? snap.workspaces[wsIdx].activePane.other : snap.workspaces[wsIdx].activePane
        if split { snap.workspaces[wsIdx].splitEnabled = true }
        var pane = snap.workspaces[wsIdx].pane(for: side)
        if newTab || split {
            let tab = TabState(path: path, selectedPath: selectPath, viewMode: pane.activeTab?.viewMode ?? .list)
            pane.tabs.append(tab)
            pane.activeTabID = tab.id
        } else if let idx = pane.activeTabIndex {
            pane.tabs[idx].history.visit(path)
            pane.tabs[idx].selectedPath = selectPath
        }
        snap.workspaces[wsIdx].setPane(pane, for: side)
        snap.workspaces[wsIdx].activePane = side
        snap.visitHistory.recordVisit(path: path)
        try store.save(snap)
        return selectPath ?? path
    }

    static func openSplit(leftPath: String, rightPath: String, store: SessionStore) throws {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        snap.workspaces[wsIdx].splitEnabled = true
        var leftPane = snap.workspaces[wsIdx].leftPane
        if let idx = leftPane.activeTabIndex { leftPane.tabs[idx].history.visit(leftPath); leftPane.tabs[idx].selectedPath = nil }
        var rightPane = snap.workspaces[wsIdx].rightPane
        if let idx = rightPane.activeTabIndex { rightPane.tabs[idx].history.visit(rightPath); rightPane.tabs[idx].selectedPath = nil }
        snap.workspaces[wsIdx].leftPane = leftPane
        snap.workspaces[wsIdx].rightPane = rightPane
        snap.visitHistory.recordVisit(path: leftPath)
        snap.visitHistory.recordVisit(path: rightPath)
        try store.save(snap)
    }

    static func addBookmark(path: String, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        if snap.workspaces[wsIdx].addBookmark(path) {
            try store.save(snap)
        }
        return "Bookmarked \(path)"
    }

    static func removeBookmark(path: String, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        guard snap.workspaces[wsIdx].removeBookmark(path) else { return "Not bookmarked: \(path)" }
        try store.save(snap)
        return "Removed bookmark \(path)"
    }

    static func reopenTab(store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        guard let record = snap.workspaces[wsIdx].closedTabs.popLast() else {
            throw FmgrCLIError.noMatch("closed tab")
        }
        var pane = snap.workspaces[wsIdx].pane(for: record.pane)
        pane.tabs.insert(record.tab, at: min(max(0, record.index), pane.tabs.count))
        pane.normalizePinnedOrder()
        pane.activeTabID = record.tab.id
        snap.workspaces[wsIdx].setPane(pane, for: record.pane)
        try store.save(snap)
        return record.tab.currentPath
    }

    static func closeTab(index: Int?, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        let side = snap.workspaces[wsIdx].activePane
        var pane = snap.workspaces[wsIdx].pane(for: side)
        guard pane.tabs.count > 1 else { throw FmgrCLIError.cannotCloseLastTab }
        let removeIdx = index.map { $0 - 1 } ?? (pane.activeTabIndex ?? 0)
        guard pane.tabs.indices.contains(removeIdx) else { throw FmgrCLIError.noMatch("tab \(index ?? 0)") }
        let closed = pane.tabs.remove(at: removeIdx)
        if pane.activeTabID == closed.id {
            pane.activeTabID = pane.tabs[min(removeIdx, pane.tabs.count - 1)].id
        }
        snap.workspaces[wsIdx].setPane(pane, for: side)
        snap.workspaces[wsIdx].pushClosedTab(ClosedTabRecord(tab: closed, pane: side, index: removeIdx))
        try store.save(snap)
        return "Closed \(closed.currentPath)"
    }

    static func togglePinTab(store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        let side = snap.workspaces[wsIdx].activePane
        var pane = snap.workspaces[wsIdx].pane(for: side)
        guard let idx = pane.activeTabIndex else { throw FmgrCLIError.noMatch("active tab") }
        let next = !pane.tabs[idx].isPinned
        pane.tabs[idx].isPinned = next
        pane.tabs[idx].pinnedPath = next ? pane.tabs[idx].currentPath : nil
        pane.normalizePinnedOrder()
        snap.workspaces[wsIdx].setPane(pane, for: side)
        try store.save(snap)
        return next ? "Pinned tab" : "Unpinned tab"
    }

    static func resetPinnedTab(store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let wsIdx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        let side = snap.workspaces[wsIdx].activePane
        var pane = snap.workspaces[wsIdx].pane(for: side)
        guard let idx = pane.activeTabIndex, let home = pane.tabs[idx].effectivePinnedPath else {
            throw FmgrCLIError.noMatch("pinned active tab")
        }
        pane.tabs[idx].history.visit(home)
        pane.tabs[idx].selectedPath = nil
        snap.workspaces[wsIdx].setPane(pane, for: side)
        try store.save(snap)
        return home
    }

    static func switchWorkspace(query: String, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        guard let idx = FmgrCLIRunner.findWorkspaceIndex(query: query, in: snap.workspaces) else {
            throw FmgrCLIError.workspaceNotFound(query)
        }
        snap.activeWorkspaceID = snap.workspaces[idx].id
        try store.save(snap)
        return snap.workspaces[idx].displayTitle
    }

    static func newWorkspace(name: String, badge: String?, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        let currentWS = snap.workspaces[FmgrCLIRunner.activeWorkspaceIndex(in: snap)]
        let start = currentWS.pane(for: currentWS.activePane).activeTab?.currentPath ?? DirectoryHistory.normalize(NSHomeDirectory())
        let ws = WorkspaceState(
            name: name,
            badge: badge,
            leftPane: PaneState(tabs: [TabState(path: start)]),
            rightPane: PaneState(tabs: [TabState(path: start)]),
            pinnedFolders: [start]
        )
        snap.workspaces.append(ws)
        snap.activeWorkspaceID = ws.id
        snap.visitHistory.recordVisit(path: start)
        try store.save(snap)
        return ws.displayTitle
    }

    static func renameWorkspace(target: String, newName: String, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        guard let idx = FmgrCLIRunner.findWorkspaceIndex(query: target, in: snap.workspaces) else {
            throw FmgrCLIError.workspaceNotFound(target)
        }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FmgrCLIError.invalidArguments("Workspace name cannot be empty") }
        snap.workspaces[idx].name = trimmed
        try store.save(snap)
        return snap.workspaces[idx].displayTitle
    }

    static func setWorkspaceBadge(target: String, badge: String?, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        guard let idx = FmgrCLIRunner.findWorkspaceIndex(query: target, in: snap.workspaces) else {
            throw FmgrCLIError.workspaceNotFound(target)
        }
        snap.workspaces[idx].badge = WorkspaceState.normalizeBadge(badge)
        try store.save(snap)
        return snap.workspaces[idx].displayTitle
    }

    static func deleteWorkspace(target: String, store: SessionStore) throws -> String {
        var snap = try FmgrCLIRunner.loadSnapshot(store)
        guard snap.workspaces.count > 1 else { throw FmgrCLIError.cannotDeleteLastWorkspace }
        guard let idx = FmgrCLIRunner.findWorkspaceIndex(query: target, in: snap.workspaces) else {
            throw FmgrCLIError.workspaceNotFound(target)
        }
        let removed = snap.workspaces.remove(at: idx)
        if snap.activeWorkspaceID == removed.id {
            snap.activeWorkspaceID = snap.workspaces[min(idx, snap.workspaces.count - 1)].id
        }
        try store.save(snap)
        return "Deleted \(removed.name)"
    }
}
