import Foundation

/// `fmgr bm list|add|rm`. Without `--ws` they act on the active workspace. `--ws <target>`
/// (1-based index, badge or name, matched as `ws switch` does) names another workspace, and
/// the active workspace stays as it is. While the GUI runs, mutations go to it as remote
/// commands (single writer); otherwise `session.json` is written here.
enum FmgrCLIBookmarkActions {
    static func parseArgs(_ args: [String], cwd: String) throws -> FmgrCLICommand {
        let (workspace, args) = try extractWorkspace(args)
        guard let sub = args.first else { return .bookmarksList(json: false, workspace: workspace) }
        if sub == "--json" {
            guard args.count == 1 else { throw FmgrCLIError.invalidArguments("Unexpected arguments after --json") }
            return .bookmarksList(json: true, workspace: workspace)
        }
        let rest = Array(args.dropFirst())
        switch sub {
        case "list":
            guard rest.isEmpty || rest == ["--json"] else { throw FmgrCLIError.invalidArguments("Usage: fmgr bm list [--json]") }
            return .bookmarksList(json: rest == ["--json"], workspace: workspace)
        case "add":
            guard rest.count <= 1 else { throw FmgrCLIError.invalidArguments("Usage: fmgr bm add [path]") }
            return .bookmarkAdd(path: FmgrCLICommand.resolvePath(rest.first ?? ".", relativeTo: cwd), workspace: workspace)
        case "rm", "remove":
            guard rest.count <= 1 else { throw FmgrCLIError.invalidArguments("Usage: fmgr bm rm [path]") }
            return .bookmarkRemove(path: FmgrCLICommand.resolvePath(rest.first ?? ".", relativeTo: cwd), workspace: workspace)
        default:
            throw FmgrCLIError.invalidArguments("Unknown bookmarks subcommand: \(sub)")
        }
    }

    /// Takes `--ws <target>` out of the arguments, wherever it stands.
    static func extractWorkspace(_ args: [String]) throws -> (workspace: String?, rest: [String]) {
        var workspace: String?, rest: [String] = [], idx = 0
        while idx < args.count {
            guard args[idx] == "--ws" else { rest.append(args[idx]); idx += 1; continue }
            idx += 1
            let value = idx < args.count ? args[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !value.isEmpty, !value.hasPrefix("-") else { throw FmgrCLIError.missingValue("--ws") }
            guard workspace == nil else { throw FmgrCLIError.invalidArguments("--ws given more than once") }
            workspace = value
            idx += 1
        }
        return (workspace, rest)
    }

    static func list(json: Bool, workspace: String?, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let folders: [String]
        if let workspace {
            let snap = FmgrCLIRunner.loadSnapshot(env.store)
            let idx = try workspaceIndex(workspace, in: snap)
            FmgrCLIRunner.pingIfRunning("bm list --ws \(workspace)", env: env)
            folders = snap.workspaces[idx].pinnedFolders
        } else {
            FmgrCLIRunner.pingIfRunning("bm list", env: env)
            let snap = FmgrCLIRunner.loadSnapshot(env.store)
            folders = snap.workspaces[FmgrCLIRunner.activeWorkspaceIndex(in: snap)].pinnedFolders
        }
        if json { return FmgrCLIResult(exitCode: 0, stdout: try FmgrCLIRunner.encodeJSON(folders) + "\n") }
        return FmgrCLIResult(exitCode: 0, stdout: folders.isEmpty ? "" : folders.joined(separator: "\n") + "\n")
    }

    static func add(path: String, workspace: String?, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        guard let workspace else {
            let target = try FmgrCLIRunner.resolveTarget(path)
            return try FmgrCLIRunner.dispatchMutation(RemoteCommand(action: .addBookmark, path: target.directory), fallback: { try FmgrCLIOfflineActions.addBookmark(path: target.directory, store: env.store) }, env: env)
        }
        var snap = FmgrCLIRunner.loadSnapshot(env.store)
        let idx = try workspaceIndex(workspace, in: snap)
        let directory = try FmgrCLIRunner.resolveTarget(path).directory
        let title = snap.workspaces[idx].displayTitle
        let command = RemoteCommand(action: .addWorkspaceBookmark, path: directory, workspaceQuery: snap.workspaces[idx].id.uuidString, name: title)
        return try FmgrCLIRunner.dispatchMutation(command, fallback: {
            guard snap.workspaces[idx].addBookmark(directory) else { return "Already bookmarked in \(title): \(directory)" }
            try env.store.save(snap)
            return "Bookmarked \(directory) in \(title)"
        }, env: env)
    }

    static func remove(path: String, workspace: String?, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let normalized = DirectoryHistory.normalize(path)
        guard let workspace else {
            return try FmgrCLIRunner.dispatchMutation(RemoteCommand(action: .removeBookmark, path: normalized), fallback: { try FmgrCLIOfflineActions.removeBookmark(path: normalized, store: env.store) }, env: env)
        }
        var snap = FmgrCLIRunner.loadSnapshot(env.store)
        let idx = try workspaceIndex(workspace, in: snap)
        let title = snap.workspaces[idx].displayTitle
        let command = RemoteCommand(action: .removeWorkspaceBookmark, path: normalized, workspaceQuery: snap.workspaces[idx].id.uuidString, name: title)
        return try FmgrCLIRunner.dispatchMutation(command, fallback: {
            guard snap.workspaces[idx].removeBookmark(normalized) else { return "Not bookmarked in \(title): \(normalized)" }
            try env.store.save(snap)
            return "Removed bookmark \(normalized) from \(title)"
        }, env: env)
    }

    private static func workspaceIndex(_ query: String, in snap: SessionSnapshot) throws -> Int {
        guard let idx = FmgrCLIRunner.findWorkspaceIndex(query: query, in: snap.workspaces) else {
            throw FmgrCLIError.workspaceNotFound(query)
        }
        return idx
    }
}
