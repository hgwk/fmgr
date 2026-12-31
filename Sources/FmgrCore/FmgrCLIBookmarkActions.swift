import Foundation

/// `fmgr bm list|add|rm`. Without `--ws` they act on the active workspace. `--ws <target>`
/// targets another workspace without switching to it (`--ws-exact` disables substring fallback).
/// `--mark <tag>` attaches a single-list dot (`--color <preset|#RRGGBB|default>` on `add`),
/// `--section <name>` scopes to one section, and `--label <text|clear>` sets a sidebar alias.
enum FmgrCLIBookmarkActions {
    static func parseArgs(_ args: [String], cwd: String) throws -> FmgrCLICommand {
        let (wsExact, afterExact) = extractFlag("--ws-exact", from: args)
        let (workspace, afterWS) = try extractOption("--ws", from: afterExact)
        let (section, afterSec) = try extractOption("--section", from: afterWS)
        let (rawMark, afterMark) = try extractOption("--mark", from: afterSec)
        let (rawColor, afterColor) = try extractOption("--color", from: afterMark)
        let (rawLabel, afterLabel) = try extractOption("--label", from: afterColor)
        let (details, restArgs) = extractFlag("--details", from: afterLabel)
        if details, let sub = restArgs.first, sub != "list", sub != "--json" {
            throw FmgrCLIError.invalidArguments("--details is only valid with 'fmgr bm list'")
        }
        if wsExact && workspace == nil {
            throw FmgrCLIError.invalidArguments("--ws-exact requires --ws")
        }
        if section != nil && rawMark != nil {
            throw FmgrCLIError.invalidArguments("Cannot combine --mark and --section")
        }
        if rawColor != nil && rawMark == nil {
            throw FmgrCLIError.invalidArguments("--color requires --mark")
        }
        let mark = BookmarkMark.normalizeTag(rawMark)
        var color: String?, resetColor = false
        if let rawColor {
            if BookmarkMarkColor.isResetKeyword(rawColor) { resetColor = true }
            else if let norm = BookmarkMarkColor.normalize(rawColor) { color = norm }
            else {
                throw FmgrCLIError.invalidArguments("Invalid --color '\(rawColor)'. Use one of: \(BookmarkMarkColor.presetDescription()), #RRGGBB, or default.")
            }
        }
        var label: String?, clearLabel = false
        if let rawLabel {
            if rawLabel.lowercased() == "clear" { clearLabel = true } else { label = rawLabel }
        }
        guard let sub = restArgs.first else {
            if rawColor != nil { throw FmgrCLIError.invalidArguments("--color is only valid with 'fmgr bm add'") }
            if rawLabel != nil { throw FmgrCLIError.invalidArguments("--label is only valid with 'fmgr bm add'") }
            return .bookmarksList(json: false, workspace: workspace, section: section, mark: mark, workspaceExact: wsExact, details: details)
        }
        if sub == "--json" {
            if rawColor != nil { throw FmgrCLIError.invalidArguments("--color is only valid with 'fmgr bm add'") }
            if rawLabel != nil { throw FmgrCLIError.invalidArguments("--label is only valid with 'fmgr bm add'") }
            guard restArgs.count == 1 else { throw FmgrCLIError.invalidArguments("Unexpected arguments after --json") }
            return .bookmarksList(json: true, workspace: workspace, section: section, mark: mark, workspaceExact: wsExact, details: details)
        }
        let rest = Array(restArgs.dropFirst())
        switch sub {
        case "list":
            if rawColor != nil { throw FmgrCLIError.invalidArguments("--color is only valid with 'fmgr bm add'") }
            if rawLabel != nil { throw FmgrCLIError.invalidArguments("--label is only valid with 'fmgr bm add'") }
            guard rest.isEmpty || rest == ["--json"] else {
                throw FmgrCLIError.invalidArguments("Usage: fmgr bm list [--mark <tag>|--section <name>] [--ws <target> [--ws-exact]] [--details] [--json]")
            }
            return .bookmarksList(json: rest == ["--json"], workspace: workspace, section: section, mark: mark, workspaceExact: wsExact, details: details)
        case "add":
            guard rest.count <= 1 else {
                throw FmgrCLIError.invalidArguments("Usage: fmgr bm add [--label <text|clear>] [--mark <tag> [--color <c>]|--section <name>] [--ws <target> [--ws-exact]] [path]")
            }
            return .bookmarkAdd(path: FmgrCLICommand.resolvePath(rest.first ?? ".", relativeTo: cwd), workspace: workspace, section: section, mark: mark, color: color, resetColor: resetColor, workspaceExact: wsExact, label: label, clearLabel: clearLabel)
        case "rm", "remove":
            if rawColor != nil { throw FmgrCLIError.invalidArguments("--color is only valid with 'fmgr bm add'") }
            if rawLabel != nil { throw FmgrCLIError.invalidArguments("--label is only valid with 'fmgr bm add'") }
            guard rest.count <= 1 else {
                throw FmgrCLIError.invalidArguments("Usage: fmgr bm rm [--mark <tag>|--section <name>] [--ws <target> [--ws-exact]] [path]")
            }
            return .bookmarkRemove(path: FmgrCLICommand.resolvePath(rest.first ?? ".", relativeTo: cwd), workspace: workspace, section: section, mark: mark, workspaceExact: wsExact)
        default:
            throw FmgrCLIError.invalidArguments("Unknown bookmarks subcommand: \(sub)")
        }
    }

    static func extractFlag(_ flag: String, from args: [String]) -> (present: Bool, rest: [String]) {
        var present = false, rest: [String] = []
        for arg in args {
            if arg == flag { present = true } else { rest.append(arg) }
        }
        return (present, rest)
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

    static func list(json: Bool, details: Bool = false, workspace: String?, section: String?, mark: String?, workspaceExact: Bool = false, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let snap = try FmgrCLIRunner.loadSnapshot(env.store)
        let wsIdx = try workspace.map { try workspaceIndex($0, exact: workspaceExact, in: snap) } ?? FmgrCLIRunner.activeWorkspaceIndex(in: snap)
        var summary = "bm list"
        if let workspace { summary += " --ws \(workspace)" }
        if let section { summary += " --section \(section)" }
        if let mark { summary += " --mark \(mark)" }
        FmgrCLIRunner.pingIfRunning(summary, env: env)
        let ws = snap.workspaces[wsIdx]
        let folders: [String]
        if let mark { folders = ws.bookmarks(withMark: mark) }
        else if let section { folders = ws.bookmarks(inSection: section) }
        else { folders = ws.pinnedFolders }
        if details {
            let rows = folders.map { FmgrCLIBookmarkDetail(path: $0, in: ws, tagColors: snap.bookmarkMarkColors) }
            let out = json ? try FmgrCLIRunner.encodeJSON(rows) : rows.map(\.tabSeparatedLine).joined(separator: "\n")
            return FmgrCLIResult(exitCode: 0, stdout: out.isEmpty ? "" : out + "\n")
        }
        if json { return FmgrCLIResult(exitCode: 0, stdout: try FmgrCLIRunner.encodeJSON(folders) + "\n") }
        return FmgrCLIResult(exitCode: 0, stdout: folders.isEmpty ? "" : folders.joined(separator: "\n") + "\n")
    }

    static func add(path: String, workspace: String?, section: String?, mark: String?, color: String?, resetColor: Bool, workspaceExact: Bool = false, label: String? = nil, clearLabel: Bool = false, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        let clearColorFlag: Bool? = resetColor ? true : nil
        let clearLabelFlag: Bool? = clearLabel ? true : nil
        guard let workspace else {
            let target = try FmgrCLIRunner.resolveTarget(path)
            let cmd = RemoteCommand(action: .addBookmark, path: target.directory, section: section, mark: mark, color: color, clearColor: clearColorFlag, label: label, clearLabel: clearLabelFlag)
            return try FmgrCLIRunner.dispatchMutation(cmd, fallback: {
                if mark == nil && section == nil && label == nil && !clearLabel {
                    return try FmgrCLIOfflineActions.addBookmark(path: target.directory, store: env.store)
                }
                var snap = try FmgrCLIRunner.loadSnapshot(env.store)
                let idx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
                let (changed, msg) = applyAdd(&snap.workspaces[idx], path: target.directory, targetLabel: nil, section: section, mark: mark, color: color, resetColor: resetColor, label: label, clearLabel: clearLabel)
                if changed { try env.store.save(snap) }
                return msg
            }, env: env)
        }
        var snap = try FmgrCLIRunner.loadSnapshot(env.store)
        let idx = try workspaceIndex(workspace, exact: workspaceExact, in: snap)
        let directory = try FmgrCLIRunner.resolveTarget(path).directory
        let title = snap.workspaces[idx].displayTitle
        let command = RemoteCommand(action: .addWorkspaceBookmark, path: directory, workspaceQuery: snap.workspaces[idx].id.uuidString, name: title, section: section, mark: mark, color: color, clearColor: clearColorFlag, label: label, clearLabel: clearLabelFlag)
        return try FmgrCLIRunner.dispatchMutation(command, fallback: {
            let (changed, msg) = applyAdd(&snap.workspaces[idx], path: directory, targetLabel: title, section: section, mark: mark, color: color, resetColor: resetColor, label: label, clearLabel: clearLabel)
            if changed { try env.store.save(snap) }
            return msg
        }, env: env)
    }

    private static func applyAdd(_ ws: inout WorkspaceState, path: String, targetLabel: String?, section: String?, mark: String?, color: String?, resetColor: Bool, label: String?, clearLabel: Bool) -> (Bool, String) {
        let suffix = targetLabel.map { " in \($0)" } ?? ""
        var changed = false
        var msg: String
        if let mark {
            changed = ws.addBookmark(path, mark: mark, color: color, resetColor: resetColor)
            msg = changed ? "Marked \(path) •\(mark)\(suffix)" : "Already marked •\(mark)\(suffix): \(path)"
        } else if let section {
            changed = ws.addBookmark(path, toSection: section)
            msg = changed ? "Bookmarked \(path) in section '\(section)'\(suffix)" : "Already in section '\(section)'\(suffix): \(path)"
        } else {
            changed = ws.addBookmark(path)
            msg = changed ? "Bookmarked \(path)\(suffix)" : "Already bookmarked\(suffix): \(path)"
        }
        if label != nil || clearLabel {
            let labelChanged = ws.setBookmarkLabel(clearLabel ? nil : label, for: path)
            if labelChanged {
                changed = true
                msg = clearLabel ? "Cleared label for \(path)\(suffix)" : "Labeled \(path) as '\(label!)'\(suffix)"
            }
        }
        return (changed, msg)
    }

    static func remove(path: String, workspace: String?, section: String?, mark: String?, workspaceExact: Bool = false, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        // Same file-to-parent rule as `add`; a folder that no longer exists must still be removable by its path.
        let normalized = (try? FmgrCLIRunner.resolveTarget(path).directory) ?? DirectoryHistory.normalize(path)
        guard let workspace else {
            let cmd = RemoteCommand(action: .removeBookmark, path: normalized, section: section, mark: mark)
            return try FmgrCLIRunner.dispatchMutation(cmd, fallback: {
                if mark == nil && section == nil { return try FmgrCLIOfflineActions.removeBookmark(path: normalized, store: env.store) }
                var snap = try FmgrCLIRunner.loadSnapshot(env.store)
                let idx = FmgrCLIRunner.activeWorkspaceIndex(in: snap)
                if let mark {
                    guard snap.workspaces[idx].removeBookmark(normalized, withMark: mark) else { return "Not marked •\(mark): \(normalized)" }
                    try env.store.save(snap)
                    return "Removed mark •\(mark) from \(normalized)"
                }
                guard snap.workspaces[idx].removeBookmark(normalized, fromSection: section!) else { return "Not in section '\(section!)': \(normalized)" }
                try env.store.save(snap)
                return "Removed bookmark \(normalized) from section '\(section!)'"
            }, env: env)
        }
        var snap = try FmgrCLIRunner.loadSnapshot(env.store)
        let idx = try workspaceIndex(workspace, exact: workspaceExact, in: snap)
        let title = snap.workspaces[idx].displayTitle
        let command = RemoteCommand(action: .removeWorkspaceBookmark, path: normalized, workspaceQuery: snap.workspaces[idx].id.uuidString, name: title, section: section, mark: mark)
        return try FmgrCLIRunner.dispatchMutation(command, fallback: {
            if let mark {
                guard snap.workspaces[idx].removeBookmark(normalized, withMark: mark) else { return "Not marked •\(mark) in \(title): \(normalized)" }
                try env.store.save(snap)
                return "Removed mark •\(mark) from \(normalized) in \(title)"
            }
            if let section {
                guard snap.workspaces[idx].removeBookmark(normalized, fromSection: section) else { return "Not in section '\(section)' of \(title): \(normalized)" }
                try env.store.save(snap)
                return "Removed bookmark \(normalized) from section '\(section)' of \(title)"
            }
            guard snap.workspaces[idx].removeBookmark(normalized) else { return "Not bookmarked in \(title): \(normalized)" }
            try env.store.save(snap)
            return "Removed bookmark \(normalized) from \(title)"
        }, env: env)
    }

    private static func workspaceIndex(_ query: String, exact: Bool, in snap: SessionSnapshot) throws -> Int {
        guard let idx = FmgrCLIRunner.findWorkspaceIndex(query: query, in: snap.workspaces, exact: exact) else {
            throw FmgrCLIError.workspaceNotFound(query)
        }
        return idx
    }
}
