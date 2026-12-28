import Foundation

/// `fmgr bm list|add|rm`. Without `--ws` they act on the active workspace. `--ws <target>`
/// (1-based index, badge or name, matched as `ws switch` does) names another workspace, and
/// the active workspace stays as it is. `--section <name>` scopes list/add/rm to one named
/// bookmark section (case-insensitive) without touching other bookmarks or sections.
enum FmgrCLIBookmarkActions {
    static func parseArgs(_ args: [String], cwd: String) throws -> FmgrCLICommand {
        let (workspace, afterWS) = try extractOption("--ws", from: args)
        let (section, restArgs) = try extractOption("--section", from: afterWS)
        guard let sub = restArgs.first else {
            return .bookmarksList(json: false, workspace: workspace, section: section)
        }
        if sub == "--json" {
            guard restArgs.count == 1 else { throw FmgrCLIError.invalidArguments("Unexpected arguments after --json") }
            return .bookmarksList(json: true, workspace: workspace, section: section)
        }
        let rest = Array(restArgs.dropFirst())
        switch sub {
        case "list":
            guard rest.isEmpty || rest == ["--json"] else {
                throw FmgrCLIError.invalidArguments("Usage: fmgr bm list [--section <name>] [--ws <target>] [--json]")
            }
            return .bookmarksList(json: rest == ["--json"], workspace: workspace, section: section)
        case "add":
            guard rest.count <= 1 else {
                throw FmgrCLIError.invalidArguments("Usage: fmgr bm add [--section <name>] [--ws <target>] [path]")
            }
            return .bookmarkAdd(path: FmgrCLICommand.resolvePath(rest.first ?? ".", relativeTo: cwd), workspace: workspace, section: section)
        case "rm", "remove":
            guard rest.count <= 1 else {
                throw FmgrCLIError.invalidArguments("Usage: fmgr bm rm [--section <name>] [--ws <target>] [path]")
            }
            return .bookmarkRemove(path: FmgrCLICommand.resolvePath(rest.first ?? ".", relativeTo: cwd), workspace: workspace, section: section)
        default:
            throw FmgrCLIError.invalidArguments("Unknown bookmarks subcommand: \(sub)")
        }
    }

    static func extractOption(_ flag: String, from args: [String]) throws -> (value: String?, rest: [String]) {
        var found: String?, rest: [String] = [], idx = 0
        while idx < args.count {
            guard args[idx] == flag else { rest.append(args[idx]); idx += 1; continue }
            idx += 1
            let value = idx < args.count ? args[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !value.isEmpty, !value.hasPrefix("-") else { throw FmgrCLIError.missingValue(flag) }
            guard found == nil else { throw FmgrCLIError.invalidArguments("\(flag) given more than once") }
            found = value
            idx += 1
        }
        return (found, rest)
    }

    static func list(json: Bool, workspace: String?, section: String?, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let snap = FmgrCLIRunner.loadSnapshot(env.store)
        let wsIdx = try workspace.map { try workspaceIndex($0, in: snap) } ?? FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        var summary = "bm list"
        if let workspace { summary += " --ws \(workspace)" }
        if let section { summary += " --section \(section)" }
        FmgrCLIRunner.pingIfRunning(summary, env: env)
        let ws = snap.workspaces[wsIdx]
        let folders = section.map { ws.bookmarks(inSection: $0) } ?? ws.pinnedFolders
        if json { return FmgrCLIResult(exitCode: 0, stdout: try FmgrCLIRunner.encodeJSON(folders) + "\n") }
        return FmgrCLIResult(exitCode: 0, stdout: folders.isEmpty ? "" : folders.joined(separator: "\n") + "\n")
    }

    static func add(path: String, workspace: String?, section: String?, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        guard let workspace else {
            let target = try FmgrCLIRunner.resolveTarget(path)
            let cmd = RemoteCommand(action: .addBookmark, path: target.directory, section: section)
            return try FmgrCLIRunner.dispatchMutation(cmd, fallback: {
                guard let section else { return try FmgrCLIOfflineActions.addBookmark(path: target.directory, store: env.store) }
                var snap = FmgrCLIRunner.loadSnapshot(env.store)
                let idx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
                let changed = snap.workspaces[idx].addBookmark(target.directory, toSection: section)
                if changed { try env.store.save(snap) }
                return changed ? "Bookmarked \(target.directory) in section '\(section)'" : "Already in section '\(section)': \(target.directory)"
            }, env: env)
        }
        var snap = FmgrCLIRunner.loadSnapshot(env.store)
        let idx = try workspaceIndex(workspace, in: snap)
        let directory = try FmgrCLIRunner.resolveTarget(path).directory
        let title = snap.workspaces[idx].displayTitle
        let command = RemoteCommand(action: .addWorkspaceBookmark, path: directory, workspaceQuery: snap.workspaces[idx].id.uuidString, name: title, section: section)
        return try FmgrCLIRunner.dispatchMutation(command, fallback: {
            if let section {
                guard snap.workspaces[idx].addBookmark(directory, toSection: section) else {
                    return "Already in section '\(section)' of \(title): \(directory)"
                }
                try env.store.save(snap)
                return "Bookmarked \(directory) in section '\(section)' of \(title)"
            }
            guard snap.workspaces[idx].addBookmark(directory) else { return "Already bookmarked in \(title): \(directory)" }
            try env.store.save(snap)
            return "Bookmarked \(directory) in \(title)"
        }, env: env)
    }

    static func remove(path: String, workspace: String?, section: String?, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let normalized = DirectoryHistory.normalize(path)
        guard let workspace else {
            let cmd = RemoteCommand(action: .removeBookmark, path: normalized, section: section)
            return try FmgrCLIRunner.dispatchMutation(cmd, fallback: {
                guard let section else { return try FmgrCLIOfflineActions.removeBookmark(path: normalized, store: env.store) }
                var snap = FmgrCLIRunner.loadSnapshot(env.store)
                let idx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
                guard snap.workspaces[idx].removeBookmark(normalized, fromSection: section) else {
                    return "Not in section '\(section)': \(normalized)"
                }
                try env.store.save(snap)
                return "Removed bookmark \(normalized) from section '\(section)'"
            }, env: env)
        }
        var snap = FmgrCLIRunner.loadSnapshot(env.store)
        let idx = try workspaceIndex(workspace, in: snap)
        let title = snap.workspaces[idx].displayTitle
        let command = RemoteCommand(action: .removeWorkspaceBookmark, path: normalized, workspaceQuery: snap.workspaces[idx].id.uuidString, name: title, section: section)
        return try FmgrCLIRunner.dispatchMutation(command, fallback: {
            if let section {
                guard snap.workspaces[idx].removeBookmark(normalized, fromSection: section) else {
                    return "Not in section '\(section)' of \(title): \(normalized)"
                }
                try env.store.save(snap)
                return "Removed bookmark \(normalized) from section '\(section)' of \(title)"
            }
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
