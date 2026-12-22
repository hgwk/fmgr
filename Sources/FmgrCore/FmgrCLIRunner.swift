import Foundation

public struct FmgrCLIResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public struct FmgrCLIEnvironment: Sendable {
    public let store: SessionStore
    public let liveStateURL: URL
    public let homeDirectory: URL
    public let currentDirectory: String
    public let isGUIRunning: @Sendable () -> Bool
    public let sendRemote: @Sendable (RemoteCommand) -> Bool
    public let launchGUI: @Sendable () -> Bool

    public init(
        store: SessionStore = SessionStore(),
        liveStateURL: URL = LiveStateStore.defaultURL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        currentDirectory: String = FileManager.default.currentDirectoryPath,
        isGUIRunning: @escaping @Sendable () -> Bool = { false },
        sendRemote: @escaping @Sendable (RemoteCommand) -> Bool = { _ in false },
        launchGUI: @escaping @Sendable () -> Bool = { false }
    ) {
        self.store = store
        self.liveStateURL = liveStateURL
        self.homeDirectory = homeDirectory
        self.currentDirectory = currentDirectory
        self.isGUIRunning = isGUIRunning
        self.sendRemote = sendRemote
        self.launchGUI = launchGUI
    }
}

public enum FmgrCLIRunner {
    public static func run(arguments: [String], env: FmgrCLIEnvironment) -> FmgrCLIResult {
        do {
            let command = try FmgrCLICommand.parse(arguments: arguments, currentDirectory: env.currentDirectory)
            return try execute(command, env: env)
        } catch {
            return FmgrCLIResult(exitCode: 1, stderr: "fmgr: \(error.localizedDescription)\n")
        }
    }

    public static func execute(_ command: FmgrCLICommand, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        switch command {
        case .help:
            return FmgrCLIResult(exitCode: 0, stdout: FmgrCLICommand.usageText + "\n")
        case .version:
            return FmgrCLIResult(exitCode: 0, stdout: "fmgr \(FmgrCLICommand.versionString)\n")
        case let .open(path, newTab, split, from, note):
            return try dispatchOpen(path: path, newTab: newTab, split: split, from: from, note: note, env: env)
        case let .jump(query, list, open, limit):
            return try handleJump(query: query, list: list, open: open, limit: limit, env: env)
        case let .recent(limit, json):
            return try handleRecent(limit: limit, json: json, env: env)
        case let .current(json):
            return try FmgrCLILiveStateActions.handleCurrent(json: json, env: env)
        case let .selection(nullDelimited, json):
            return try FmgrCLILiveStateActions.handleSelection(nullDelimited: nullDelimited, json: json, env: env)
        case let .tabs(all, json):
            return try handleTabs(all: all, json: json, env: env)
        case let .tabClose(index):
            return try dispatchMutation(RemoteCommand(action: .closeTab, index: index), fallback: { try FmgrCLIOfflineActions.closeTab(index: index, store: env.store) }, env: env)
        case .tabPin:
            return try dispatchMutation(RemoteCommand(action: .pinTab), fallback: { try FmgrCLIOfflineActions.togglePinTab(store: env.store) }, env: env)
        case .tabReset:
            return try dispatchMutation(RemoteCommand(action: .resetTab), fallback: { try FmgrCLIOfflineActions.resetPinnedTab(store: env.store) }, env: env)
        case .reopen:
            return try dispatchMutation(RemoteCommand(action: .reopen), fallback: { try FmgrCLIOfflineActions.reopenTab(store: env.store) }, env: env)
        case let .workspacesList(json):
            return try handleWorkspaces(json: json, env: env)
        case let .workspaceSwitch(query):
            return try dispatchMutation(RemoteCommand(action: .switchWorkspace, workspaceQuery: query), fallback: { try FmgrCLIOfflineActions.switchWorkspace(query: query, store: env.store) }, env: env)
        case let .workspaceNew(name, badge):
            return try dispatchMutation(RemoteCommand(action: .newWorkspace, name: name, badge: badge), fallback: { try FmgrCLIOfflineActions.newWorkspace(name: name, badge: badge, store: env.store) }, env: env)
        case let .workspaceRename(target, newName):
            return try dispatchMutation(RemoteCommand(action: .renameWorkspace, workspaceQuery: target, name: newName), fallback: { try FmgrCLIOfflineActions.renameWorkspace(target: target, newName: newName, store: env.store) }, env: env)
        case let .workspaceBadge(target, badge):
            return try dispatchMutation(RemoteCommand(action: .setWorkspaceBadge, workspaceQuery: target, badge: badge), fallback: { try FmgrCLIOfflineActions.setWorkspaceBadge(target: target, badge: badge, store: env.store) }, env: env)
        case let .workspaceRemove(target):
            return try dispatchMutation(RemoteCommand(action: .deleteWorkspace, workspaceQuery: target), fallback: { try FmgrCLIOfflineActions.deleteWorkspace(target: target, store: env.store) }, env: env)
        case let .bookmarksList(json):
            return try handleBookmarksList(json: json, env: env)
        case let .bookmarkAdd(path):
            let target = try resolveTarget(path)
            return try dispatchMutation(RemoteCommand(action: .addBookmark, path: target.directory), fallback: { try FmgrCLIOfflineActions.addBookmark(path: target.directory, store: env.store) }, env: env)
        case let .bookmarkRemove(path):
            let normalized = DirectoryHistory.normalize(path)
            return try dispatchMutation(RemoteCommand(action: .removeBookmark, path: normalized), fallback: { try FmgrCLIOfflineActions.removeBookmark(path: normalized, store: env.store) }, env: env)
        case let .diff(leftPath, rightPath, json):
            return try handleDiff(leftPath: leftPath, rightPath: rightPath, json: json, env: env)
        case let .skill(subcommand):
            return FmgrCLISkillActions.handle(subcommand, env: env)
        }
    }

    /// Resolves a workspace by 1-based index, exact case-insensitive name, badge, or substring.
    public static func findWorkspaceIndex(query: String, in workspaces: [WorkspaceState]) -> Int? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let oneBased = Int(trimmed), workspaces.indices.contains(oneBased - 1) { return oneBased - 1 }
        let lower = trimmed.lowercased()
        if let idx = workspaces.firstIndex(where: { $0.name.lowercased() == lower }) { return idx }
        if let idx = workspaces.firstIndex(where: { $0.displayBadge == trimmed }) { return idx }
        return workspaces.firstIndex(where: { $0.displayTitle.lowercased().contains(lower) })
    }

    static func loadSnapshot(_ store: SessionStore) -> SessionSnapshot {
        store.load() ?? SessionController.defaultSnapshot()
    }

    static func activeWorkspaceIndex(in snap: SessionSnapshot) -> Int {
        snap.workspaces.firstIndex(where: { $0.id == snap.activeWorkspaceID }) ?? 0
    }

    private static func resolveTarget(_ path: String) throws -> (directory: String, selectFile: String?) {
        let normalized = DirectoryHistory.normalize(path)
        guard FileManager.default.fileExists(atPath: normalized) else { throw FmgrCLIError.pathNotFound(normalized) }
        if LocalFileSystemEngine().directoryExists(at: URL(fileURLWithPath: normalized)) {
            return (normalized, nil)
        }
        let parent = DirectoryHistory.parentPath(of: normalized) ?? "/"
        return (parent, normalized)
    }

    private static func dispatchOpen(
        path: String,
        newTab: Bool,
        split: Bool,
        from: String? = nil,
        note: String? = nil,
        env: FmgrCLIEnvironment
    ) throws -> FmgrCLIResult {
        let target = try resolveTarget(path)
        if env.isGUIRunning() {
            let cmd = RemoteCommand(
                action: .open,
                path: target.directory,
                selectPath: target.selectFile,
                newTab: newTab,
                split: split,
                from: from,
                note: note
            )
            return env.sendRemote(cmd)
                ? FmgrCLIResult(exitCode: 0, stdout: (target.selectFile ?? target.directory) + "\n")
                : FmgrCLIResult(exitCode: 1, stderr: "fmgr: failed to deliver command to running app\n")
        }
        let message = try FmgrCLIOfflineActions.open(path: target.directory, selectPath: target.selectFile, newTab: newTab, split: split, store: env.store)
        _ = env.launchGUI()
        return FmgrCLIResult(exitCode: 0, stdout: message + "\n")
    }

    private static func dispatchMutation(
        _ command: RemoteCommand,
        fallback: () throws -> String,
        env: FmgrCLIEnvironment
    ) throws -> FmgrCLIResult {
        if env.isGUIRunning() {
            guard env.sendRemote(command) else {
                return FmgrCLIResult(exitCode: 1, stderr: "fmgr: failed to deliver command to running app\n")
            }
            let note = command.path ?? command.name ?? command.workspaceQuery ?? command.action.rawValue
            return FmgrCLIResult(exitCode: 0, stdout: "Sent \(command.action.rawValue): \(note)\n")
        }
        return FmgrCLIResult(exitCode: 0, stdout: try fallback() + "\n")
    }

    private static func pingIfRunning(_ summary: String, env: FmgrCLIEnvironment) {
        guard env.isGUIRunning() else { return }
        _ = env.sendRemote(RemoteCommand(action: .activityPing, summary: summary))
    }

    private static func handleJump(query: String, list: Bool, open: Bool, limit: Int, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let snap = loadSnapshot(env.store)
        let ws = snap.workspaces[activeWorkspaceIndex(in: snap)]
        let hits = snap.visitHistory.search(query: query, pinnedFolders: ws.pinnedFolders, limit: limit)
        guard let best = hits.first else { throw FmgrCLIError.noMatch(query) }
        if open { return try dispatchOpen(path: best.path, newTab: false, split: false, env: env) }
        pingIfRunning("j \(query)", env: env)
        return FmgrCLIResult(exitCode: 0, stdout: (list ? hits.map(\.path).joined(separator: "\n") : best.path) + "\n")
    }

    private static func handleRecent(limit: Int, json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        pingIfRunning("recent", env: env)
        let entries = loadSnapshot(env.store).visitHistory.topEntries(limit: limit)
        if json { return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(entries) + "\n") }
        let out = entries.map { "\($0.count)\t\($0.path)" }.joined(separator: "\n")
        return FmgrCLIResult(exitCode: 0, stdout: out.isEmpty ? "" : out + "\n")
    }

    private static func handleTabs(all: Bool, json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        pingIfRunning(all ? "tabs --all" : "tabs", env: env)
        struct TabRow: Codable { let index: Int; let workspace: String; let pane: String; let pinned: Bool; let active: Bool; let path: String }
        let snap = loadSnapshot(env.store)
        let workspaces = all ? snap.workspaces : [snap.workspaces[activeWorkspaceIndex(in: snap)]]
        var rows: [TabRow] = []
        for ws in workspaces {
            let panes: [(PaneSide, PaneState)] = ws.splitEnabled ? [(.left, ws.leftPane), (.right, ws.rightPane)] : [(ws.activePane, ws.pane(for: ws.activePane))]
            for (side, pane) in panes {
                for (idx, tab) in pane.tabs.enumerated() {
                    rows.append(TabRow(index: idx + 1, workspace: ws.name, pane: side.rawValue, pinned: tab.isPinned, active: ws.id == snap.activeWorkspaceID && side == ws.activePane && tab.id == pane.activeTabID, path: tab.currentPath))
                }
            }
        }
        if json { return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(rows) + "\n") }
        let lines = rows.map { "\($0.active ? "*" : " ")\($0.pinned ? "P" : " ") \($0.index). [\($0.workspace)/\($0.pane)] \($0.path)" }
        return FmgrCLIResult(exitCode: 0, stdout: lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n")
    }

    private static func handleWorkspaces(json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        pingIfRunning("ws list", env: env)
        struct WSRow: Codable { let index: Int; let name: String; let badge: String?; let active: Bool; let bookmarks: Int; let tabs: Int }
        let snap = loadSnapshot(env.store)
        let rows = snap.workspaces.enumerated().map { idx, ws in
            WSRow(index: idx + 1, name: ws.name, badge: ws.displayBadge, active: ws.id == snap.activeWorkspaceID, bookmarks: ws.pinnedFolders.count, tabs: ws.leftPane.tabs.count + (ws.splitEnabled ? ws.rightPane.tabs.count : 0))
        }
        if json { return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(rows) + "\n") }
        let lines = rows.map { r in "\(r.active ? "*" : " ") \(r.index). \(r.badge.map { "\($0) " } ?? "")\(r.name) (\(r.tabs) tabs, \(r.bookmarks) bm)" }
        return FmgrCLIResult(exitCode: 0, stdout: lines.joined(separator: "\n") + "\n")
    }

    private static func handleDiff(leftPath: String, rightPath: String, json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let engine = LocalFileSystemEngine()
        let leftNorm = DirectoryHistory.normalize(leftPath)
        let rightNorm = DirectoryHistory.normalize(rightPath)
        let leftURL = URL(fileURLWithPath: leftNorm)
        let rightURL = URL(fileURLWithPath: rightNorm)
        guard FileManager.default.fileExists(atPath: leftNorm) else { throw FmgrCLIError.pathNotFound(leftNorm) }
        guard engine.directoryExists(at: leftURL) else { throw FmgrCLIError.notADirectory(leftNorm) }
        guard FileManager.default.fileExists(atPath: rightNorm) else { throw FmgrCLIError.pathNotFound(rightNorm) }
        guard engine.directoryExists(at: rightURL) else { throw FmgrCLIError.notADirectory(rightNorm) }
        let leftEntries = try engine.contents(of: leftURL, includeHidden: false)
        let rightEntries = try engine.contents(of: rightURL, includeHidden: false)
        let result = DirectoryDiff.compare(left: leftEntries, right: rightEntries)
        if json {
            pingIfRunning("diff", env: env)
            return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(result.summary) + "\n")
        }
        if env.isGUIRunning() {
            _ = env.sendRemote(RemoteCommand(action: .diff, path: leftNorm, secondaryPath: rightNorm))
        } else {
            try FmgrCLIOfflineActions.openSplit(leftPath: leftNorm, rightPath: rightNorm, store: env.store)
            _ = env.launchGUI()
        }
        return FmgrCLIResult(exitCode: 0, stdout: result.summary.compactText + "\n")
    }

    private static func handleBookmarksList(json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        pingIfRunning("bm list", env: env)
        let snap = loadSnapshot(env.store)
        let folders = snap.workspaces[activeWorkspaceIndex(in: snap)].pinnedFolders
        if json { return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(folders) + "\n") }
        return FmgrCLIResult(exitCode: 0, stdout: folders.isEmpty ? "" : folders.joined(separator: "\n") + "\n")
    }

    private static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
