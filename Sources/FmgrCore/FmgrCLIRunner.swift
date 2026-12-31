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
    public let readStandardInput: @Sendable () -> Data
    /// How long to wait for the running app to save a workspace that was just created or renamed.
    public let workspaceLookupTimeout: TimeInterval

    public init(
        store: SessionStore = SessionStore(),
        liveStateURL: URL = LiveStateStore.defaultURL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        currentDirectory: String = FileManager.default.currentDirectoryPath,
        isGUIRunning: @escaping @Sendable () -> Bool = { false },
        sendRemote: @escaping @Sendable (RemoteCommand) -> Bool = { _ in false },
        launchGUI: @escaping @Sendable () -> Bool = { false },
        readStandardInput: @escaping @Sendable () -> Data = { FileHandle.standardInput.readDataToEndOfFile() },
        workspaceLookupTimeout: TimeInterval = 1
    ) {
        self.store = store
        self.liveStateURL = liveStateURL
        self.homeDirectory = homeDirectory
        self.currentDirectory = currentDirectory
        self.isGUIRunning = isGUIRunning
        self.sendRemote = sendRemote
        self.launchGUI = launchGUI
        self.readStandardInput = readStandardInput
        self.workspaceLookupTimeout = workspaceLookupTimeout
    }
}

public enum FmgrCLIRunner {
    public static func run(arguments: [String], env: FmgrCLIEnvironment) -> FmgrCLIResult {
        let result = runPlain(arguments: arguments, env: env)
        return FmgrCLIJSONFailure.isRequested(by: arguments) ? FmgrCLIJSONFailure.addingPayload(to: result) : result
    }

    private static func runPlain(arguments: [String], env: FmgrCLIEnvironment) -> FmgrCLIResult {
        do {
            let command = try FmgrCLICommand.parse(arguments: arguments, currentDirectory: env.currentDirectory)
            return try execute(command, env: env)
        } catch {
            return FmgrCLIResult(exitCode: 1, stderr: "fmgr: \(error.localizedDescription)\n")
        }
    }

    public static func execute(_ command: FmgrCLICommand, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        guard writesSessionOffline(command), !env.isGUIRunning() else { return try perform(command, env: env) }
        return try FmgrCLIOfflineActions.withSessionLock(env.store) { try perform(command, env: env) }
    }

    /// Commands that load, change, and save the session file themselves when the app is not running.
    private static func writesSessionOffline(_ command: FmgrCLICommand) -> Bool {
        switch command {
        case .open, .tabClose, .tabPin, .tabReset, .reopen, .workspaceSwitch, .workspaceNew, .workspaceRename,
             .workspaceBadge, .workspaceRemove, .bookmarkAdd, .bookmarkRemove:
            return true
        case let .jump(_, _, open, _): return open
        case let .diff(_, _, recursive, json): return !recursive && !json
        case .help, .version, .recent, .current, .selection, .tabs, .workspacesList, .bookmarksList, .skill:
            return false
        // Takes the lock itself, after reading standard input.
        case .select: return false
        }
    }

    private static func perform(_ command: FmgrCLICommand, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        switch command {
        case .help:
            return FmgrCLIResult(exitCode: 0, stdout: FmgrCLICommand.usageText + "\n")
        case .version:
            return FmgrCLIResult(exitCode: 0, stdout: "fmgr \(FmgrCLICommand.versionString)\n")
        case let .open(path, newTab, split, from, note):
            return try dispatchOpen(path: path, newTab: newTab, split: split, from: from, note: note, env: env)
        case let .select(source, newTab, split, from, note):
            return try FmgrCLISelectActions.handle(source: source, newTab: newTab, split: split, from: from, note: note, env: env)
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
            try FmgrCLIWorkspacePreflight.requireWorkspace(query, env: env)
            return try dispatchMutation(RemoteCommand(action: .switchWorkspace, workspaceQuery: query), fallback: { try FmgrCLIOfflineActions.switchWorkspace(query: query, store: env.store) }, env: env)
        case let .workspaceNew(name, badge):
            return try dispatchMutation(RemoteCommand(action: .newWorkspace, name: name, badge: badge), fallback: { try FmgrCLIOfflineActions.newWorkspace(name: name, badge: badge, store: env.store) }, env: env)
        case let .workspaceRename(target, newName):
            try FmgrCLIWorkspacePreflight.requireWorkspace(target, env: env)
            return try dispatchMutation(RemoteCommand(action: .renameWorkspace, workspaceQuery: target, name: newName), fallback: { try FmgrCLIOfflineActions.renameWorkspace(target: target, newName: newName, store: env.store) }, env: env)
        case let .workspaceBadge(target, badge):
            try FmgrCLIWorkspacePreflight.requireWorkspace(target, env: env)
            return try dispatchMutation(RemoteCommand(action: .setWorkspaceBadge, workspaceQuery: target, badge: badge), fallback: { try FmgrCLIOfflineActions.setWorkspaceBadge(target: target, badge: badge, store: env.store) }, env: env)
        case let .workspaceRemove(target):
            try FmgrCLIWorkspacePreflight.requireWorkspace(target, env: env)
            return try dispatchMutation(RemoteCommand(action: .deleteWorkspace, workspaceQuery: target), fallback: { try FmgrCLIOfflineActions.deleteWorkspace(target: target, store: env.store) }, env: env)
        case let .bookmarksList(json, workspace, section, mark, wsExact, details):
            return try FmgrCLIBookmarkActions.list(json: json, details: details, workspace: workspace, section: section, mark: mark, workspaceExact: wsExact, env: env)
        case let .bookmarkAdd(path, workspace, section, mark, color, resetColor, wsExact, label, clearLabel):
            return try FmgrCLIBookmarkActions.add(path: path, workspace: workspace, section: section, mark: mark, color: color, resetColor: resetColor, workspaceExact: wsExact, label: label, clearLabel: clearLabel, env: env)
        case let .bookmarkRemove(path, workspace, section, mark, wsExact):
            return try FmgrCLIBookmarkActions.remove(path: path, workspace: workspace, section: section, mark: mark, workspaceExact: wsExact, env: env)
        case let .diff(leftPath, rightPath, recursive, json):
            return try FmgrCLIDiffActions.handleDiff(leftPath: leftPath, rightPath: rightPath, recursive: recursive, json: json, env: env)
        case let .skill(subcommand, json):
            return FmgrCLISkillActions.handle(subcommand, json: json, env: env)
        }
    }

    /// Resolves a workspace by 1-based index, exact case-insensitive name, badge, or (unless `exact`) substring.
    public static func findWorkspaceIndex(query: String, in workspaces: [WorkspaceState], exact: Bool = false) -> Int? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let oneBased = Int(trimmed), workspaces.indices.contains(oneBased - 1) { return oneBased - 1 }
        let lower = trimmed.lowercased()
        if let idx = workspaces.firstIndex(where: { $0.name.lowercased() == lower }) { return idx }
        if let idx = workspaces.firstIndex(where: { $0.displayBadge == trimmed }) { return idx }
        guard !exact else { return nil }
        return workspaces.firstIndex(where: { $0.displayTitle.lowercased().contains(lower) })
    }

    /// Throws on an unusable session file instead of falling back to defaults that a later save would write over it.
    static func loadSnapshot(_ store: SessionStore) throws -> SessionSnapshot {
        switch store.loadResult() {
        case let .loaded(snapshot): return snapshot
        case .missing: return SessionController.defaultSnapshot()
        case let .corrupt(error):
            throw SessionStoreError.corruptSession(path: store.fileURL.path, reason: error.localizedDescription)
        }
    }

    static func activeWorkspaceIndex(in snap: SessionSnapshot) -> Int {
        snap.workspaces.firstIndex(where: { $0.id == snap.activeWorkspaceID }) ?? 0
    }

    static func resolveTarget(_ path: String) throws -> (directory: String, selectFile: String?) {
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

    static func dispatchMutation(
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

    static func pingIfRunning(_ summary: String, env: FmgrCLIEnvironment) {
        guard env.isGUIRunning() else { return }
        _ = env.sendRemote(RemoteCommand(action: .activityPing, summary: summary))
    }

    private static func handleJump(query: String, list: Bool, open: Bool, limit: Int, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let snap = try loadSnapshot(env.store)
        let ws = snap.workspaces[activeWorkspaceIndex(in: snap)]
        let hits = snap.visitHistory.search(query: query, pinnedFolders: ws.pinnedFolders, limit: limit)
        guard let best = hits.first else { throw FmgrCLIError.noMatch(query) }
        if open { return try dispatchOpen(path: best.path, newTab: false, split: false, env: env) }
        pingIfRunning("j \(query)", env: env)
        return FmgrCLIResult(exitCode: 0, stdout: (list ? hits.map(\.path).joined(separator: "\n") : best.path) + "\n")
    }

    private static func handleRecent(limit: Int, json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        pingIfRunning("recent", env: env)
        let entries = try loadSnapshot(env.store).visitHistory.topEntries(limit: limit)
        if json { return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(entries) + "\n") }
        let out = entries.map { "\($0.count)\t\($0.path)" }.joined(separator: "\n")
        return FmgrCLIResult(exitCode: 0, stdout: out.isEmpty ? "" : out + "\n")
    }

    private static func handleTabs(all: Bool, json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        pingIfRunning(all ? "tabs --all" : "tabs", env: env)
        struct TabRow: Codable { let index: Int; let workspace: String; let pane: String; let pinned: Bool; let active: Bool; let path: String }
        let snap = try loadSnapshot(env.store)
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
        let snap = try loadSnapshot(env.store)
        let rows = snap.workspaces.enumerated().map { idx, ws in
            WSRow(index: idx + 1, name: ws.name, badge: ws.displayBadge, active: ws.id == snap.activeWorkspaceID, bookmarks: ws.pinnedFolders.count, tabs: ws.leftPane.tabs.count + (ws.splitEnabled ? ws.rightPane.tabs.count : 0))
        }
        if json { return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(rows) + "\n") }
        let lines = rows.map { r in "\(r.active ? "*" : " ") \(r.index). \(r.badge.map { "\($0) " } ?? "")\(r.name) (\(r.tabs) tabs, \(r.bookmarks) bm)" }
        return FmgrCLIResult(exitCode: 0, stdout: lines.joined(separator: "\n") + "\n")
    }

    static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
