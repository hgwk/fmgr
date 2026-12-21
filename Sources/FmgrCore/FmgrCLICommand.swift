import Foundation

public enum FmgrCLICommand: Equatable, Sendable {
    case help
    case version
    case open(path: String, newTab: Bool, split: Bool)
    case jump(query: String, list: Bool, open: Bool, limit: Int)
    case recent(limit: Int, json: Bool)
    case current(json: Bool)
    case selection(nullDelimited: Bool, json: Bool)
    case tabs(all: Bool, json: Bool)
    case tabClose(index: Int?)
    case tabPin
    case tabReset
    case reopen
    case workspacesList(json: Bool)
    case workspaceSwitch(query: String)
    case workspaceNew(name: String, badge: String?)
    case workspaceRename(target: String, newName: String)
    case workspaceBadge(target: String, badge: String?)
    case workspaceRemove(target: String)
    case bookmarksList(json: Bool)
    case bookmarkAdd(path: String)
    case bookmarkRemove(path: String)
    case skill(FmgrSkillSubcommand)

    public static let versionString = "0.1.0"

    public static let usageText = """
    fmgr \(versionString) — context-preserving macOS file manager CLI

    Usage:
      fmgr                                    Launch the GUI app
      fmgr [open] [path] [-n] [-s]            Open path (-n new tab, -s other pane)
      fmgr jump|j <query> [--list|--open] [-n N]
                                              Top frecency/bookmark match (e.g. cd "$(fmgr j work)")
      fmgr ws|workspaces [list] [--json]      List workspaces
      fmgr ws switch <target>                 Switch workspace by index, badge, or name
      fmgr switch <target>                    Shorthand for 'fmgr ws switch'
      fmgr ws new <name> [--badge <emoji>]    Create a workspace
      fmgr ws rename <target> <new-name>      Rename a workspace
      fmgr ws badge <target> <emoji|clear>    Set or clear a workspace badge
      fmgr ws rm <target>                     Delete a workspace
      fmgr bm|bookmarks [list] [--json]       List bookmarks in active workspace
      fmgr bm add|rm [path]                   Add or remove a bookmark (default: .)
      fmgr tabs [--all] [--json]              List open tabs (--all includes all workspaces)
      fmgr tab close [index]                  Close active tab (or 1-based tab index)
      fmgr tab pin                            Toggle pin on active tab
      fmgr tab reset                          Return pinned active tab to its home folder
      fmgr reopen                             Reopen last closed tab
      fmgr recent [-n N] [--json]             List recent visited folders
      fmgr current [--json]                   Show active GUI workspace, panes, and selection
      fmgr selection|sel [--null|-0|--json]   Print currently selected paths in GUI
      fmgr skill <setup|status|remove|show>   Set up AI agents to use fmgr
      fmgr --help | --version                 Show help or version
    """

    public static func resolvePath(_ raw: String, relativeTo cwd: String) -> String {
        if raw.hasPrefix("~") || raw.hasPrefix("/") {
            return DirectoryHistory.normalize(raw)
        }
        return DirectoryHistory.normalize((cwd as NSString).appendingPathComponent(raw))
    }

    public static func parse(
        arguments: [String],
        currentDirectory: String = FileManager.default.currentDirectoryPath
    ) throws -> FmgrCLICommand {
        guard let first = arguments.first else {
            return .open(path: resolvePath(".", relativeTo: currentDirectory), newTab: false, split: false)
        }
        let rest = Array(arguments.dropFirst())
        switch first {
        case "-h", "--help", "help": return .help
        case "-v", "--version", "version": return .version
        case "open": return try parseOpen(rest, cwd: currentDirectory)
        case "jump", "j": return try parseJump(rest)
        case "recent": return try parseRecent(rest)
        case "current": return try parseCurrent(rest)
        case "selection", "sel": return try parseSelection(rest)
        case "tabs": return try parseTabs(rest)
        case "tab": return try parseTab(rest)
        case "reopen":
            guard rest.isEmpty else { throw FmgrCLIError.invalidArguments("Unexpected arguments for 'reopen'") }
            return .reopen
        case "switch":
            let query = rest.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { throw FmgrCLIError.invalidArguments("Usage: fmgr switch <target>") }
            return .workspaceSwitch(query: query)
        case "workspaces", "ws": return try parseWorkspaces(rest)
        case "bookmarks", "bm": return try parseBookmarks(rest, cwd: currentDirectory)
        case "skill": return try parseSkill(rest)
        default:
            if first == "-n" || first == "--new-tab" || first == "-s" || first == "--split" {
                return try parseOpen(arguments, cwd: currentDirectory)
            }
            if first.hasPrefix("-") { throw FmgrCLIError.invalidArguments("Unknown option: \(first)") }
            return try parseOpen(arguments, cwd: currentDirectory)
        }
    }

    private static func parseOpen(_ args: [String], cwd: String) throws -> FmgrCLICommand {
        var newTab = false, split = false, pathArg: String?
        for arg in args {
            switch arg {
            case "-n", "--new-tab": newTab = true
            case "-s", "--split": split = true
            default:
                if arg.hasPrefix("-") { throw FmgrCLIError.invalidArguments("Unknown option: \(arg)") }
                if pathArg != nil { throw FmgrCLIError.invalidArguments("Too many path arguments for 'open'") }
                pathArg = arg
            }
        }
        return .open(path: resolvePath(pathArg ?? ".", relativeTo: cwd), newTab: newTab, split: split)
    }

    private static func parseJump(_ args: [String]) throws -> FmgrCLICommand {
        var list = false, open = false, limit = 25, terms: [String] = []
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "--list", "-l": list = true
            case "--open", "-o": open = true
            case "-n", "--limit":
                idx += 1
                guard idx < args.count, let parsed = Int(args[idx]), parsed > 0 else { throw FmgrCLIError.missingValue(arg) }
                limit = parsed
            default:
                if arg.hasPrefix("-") { throw FmgrCLIError.invalidArguments("Unknown option: \(arg)") }
                terms.append(arg)
            }
            idx += 1
        }
        let query = terms.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw FmgrCLIError.invalidArguments("Usage: fmgr jump <query> [--list|--open] [-n N]") }
        return .jump(query: query, list: list, open: open, limit: limit)
    }

    private static func parseRecent(_ args: [String]) throws -> FmgrCLICommand {
        var limit = 20, json = false, idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "--json": json = true
            case "-n", "--limit":
                idx += 1
                guard idx < args.count, let parsed = Int(args[idx]), parsed > 0 else { throw FmgrCLIError.missingValue(arg) }
                limit = parsed
            default: throw FmgrCLIError.invalidArguments("Unknown option: \(arg)")
            }
            idx += 1
        }
        return .recent(limit: limit, json: json)
    }

    private static func parseCurrent(_ args: [String]) throws -> FmgrCLICommand {
        guard args.isEmpty || args == ["--json"] else {
            throw FmgrCLIError.invalidArguments("Usage: fmgr current [--json]")
        }
        return .current(json: args == ["--json"])
    }

    private static func parseSelection(_ args: [String]) throws -> FmgrCLICommand {
        var nullDelimited = false, json = false
        for arg in args {
            switch arg {
            case "--null", "-0": nullDelimited = true
            case "--json": json = true
            default: throw FmgrCLIError.invalidArguments("Unknown option: \(arg)")
            }
        }
        if nullDelimited && json {
            throw FmgrCLIError.invalidArguments("Cannot combine --null and --json")
        }
        return .selection(nullDelimited: nullDelimited, json: json)
    }

    private static func parseTabs(_ args: [String]) throws -> FmgrCLICommand {
        var all = false, json = false
        for arg in args {
            switch arg {
            case "--all", "-a": all = true
            case "--json": json = true
            default: throw FmgrCLIError.invalidArguments("Unknown option: \(arg)")
            }
        }
        return .tabs(all: all, json: json)
    }

    private static func parseTab(_ args: [String]) throws -> FmgrCLICommand {
        guard let sub = args.first else { throw FmgrCLIError.invalidArguments("Usage: fmgr tab <close [index]|pin|reset>") }
        let rest = Array(args.dropFirst())
        switch sub {
        case "close":
            if rest.isEmpty { return .tabClose(index: nil) }
            guard rest.count == 1, let oneBased = Int(rest[0]), oneBased > 0 else {
                throw FmgrCLIError.invalidArguments("Usage: fmgr tab close [1-based-index]")
            }
            return .tabClose(index: oneBased)
        case "pin":
            guard rest.isEmpty else { throw FmgrCLIError.invalidArguments("Unexpected arguments for 'tab pin'") }
            return .tabPin
        case "reset":
            guard rest.isEmpty else { throw FmgrCLIError.invalidArguments("Unexpected arguments for 'tab reset'") }
            return .tabReset
        default:
            throw FmgrCLIError.invalidArguments("Unknown tab subcommand: \(sub)")
        }
    }

    private static func parseWorkspaces(_ args: [String]) throws -> FmgrCLICommand {
        guard let sub = args.first else { return .workspacesList(json: false) }
        if sub == "--json" {
            guard args.count == 1 else { throw FmgrCLIError.invalidArguments("Unexpected arguments after --json") }
            return .workspacesList(json: true)
        }
        let rest = Array(args.dropFirst())
        switch sub {
        case "list":
            guard rest.isEmpty || rest == ["--json"] else { throw FmgrCLIError.invalidArguments("Usage: fmgr ws list [--json]") }
            return .workspacesList(json: rest == ["--json"])
        case "switch":
            let q = rest.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { throw FmgrCLIError.invalidArguments("Usage: fmgr ws switch <target>") }
            return .workspaceSwitch(query: q)
        case "new":
            var badge: String?, names: [String] = [], idx = 0
            while idx < rest.count {
                if rest[idx] == "--badge" {
                    idx += 1
                    guard idx < rest.count else { throw FmgrCLIError.missingValue("--badge") }
                    badge = WorkspaceState.normalizeBadge(rest[idx])
                } else if rest[idx].hasPrefix("-") {
                    throw FmgrCLIError.invalidArguments("Unknown option: \(rest[idx])")
                } else {
                    names.append(rest[idx])
                }
                idx += 1
            }
            let name = names.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw FmgrCLIError.invalidArguments("Usage: fmgr ws new <name> [--badge <emoji>]") }
            return .workspaceNew(name: name, badge: badge)
        case "rename":
            guard rest.count >= 2 else { throw FmgrCLIError.invalidArguments("Usage: fmgr ws rename <target> <new-name>") }
            return .workspaceRename(target: rest[0], newName: rest.dropFirst().joined(separator: " "))
        case "badge":
            guard rest.count == 2 else { throw FmgrCLIError.invalidArguments("Usage: fmgr ws badge <target> <emoji|clear>") }
            let raw = rest[1].trimmingCharacters(in: .whitespacesAndNewlines)
            return .workspaceBadge(target: rest[0], badge: raw.lowercased() == "clear" ? nil : WorkspaceState.normalizeBadge(raw))
        case "rm", "remove", "delete":
            let q = rest.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { throw FmgrCLIError.invalidArguments("Usage: fmgr ws rm <target>") }
            return .workspaceRemove(target: q)
        default:
            throw FmgrCLIError.invalidArguments("Unknown workspace subcommand: \(sub)")
        }
    }

    private static func parseBookmarks(_ args: [String], cwd: String) throws -> FmgrCLICommand {
        guard let sub = args.first else { return .bookmarksList(json: false) }
        if sub == "--json" {
            guard args.count == 1 else { throw FmgrCLIError.invalidArguments("Unexpected arguments after --json") }
            return .bookmarksList(json: true)
        }
        let rest = Array(args.dropFirst())
        switch sub {
        case "list":
            guard rest.isEmpty || rest == ["--json"] else { throw FmgrCLIError.invalidArguments("Usage: fmgr bm list [--json]") }
            return .bookmarksList(json: rest == ["--json"])
        case "add":
            guard rest.count <= 1 else { throw FmgrCLIError.invalidArguments("Usage: fmgr bm add [path]") }
            return .bookmarkAdd(path: resolvePath(rest.first ?? ".", relativeTo: cwd))
        case "rm", "remove":
            guard rest.count <= 1 else { throw FmgrCLIError.invalidArguments("Usage: fmgr bm rm [path]") }
            return .bookmarkRemove(path: resolvePath(rest.first ?? ".", relativeTo: cwd))
        default:
            throw FmgrCLIError.invalidArguments("Unknown bookmarks subcommand: \(sub)")
        }
    }

    private static func parseSkill(_ args: [String]) throws -> FmgrCLICommand {
        guard let sub = args.first else { return .skill(.status) }
        guard args.count == 1 else {
            throw FmgrCLIError.invalidArguments("Usage: fmgr skill <setup|status|remove|show>")
        }
        guard let parsed = FmgrSkillSubcommand(rawValue: sub) else {
            throw FmgrCLIError.invalidArguments("Unknown skill subcommand: \(sub)")
        }
        return .skill(parsed)
    }
}
