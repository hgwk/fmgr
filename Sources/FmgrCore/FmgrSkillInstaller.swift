import Foundation

public enum FmgrSkillSubcommand: String, Equatable, Sendable {
    case setup
    case status
    case remove
    case show
}

public enum SkillEntryState: String, Equatable, Sendable {
    case installed
    case missing
    case conflict
}

public struct SkillLocationStatus: Equatable, Sendable {
    public let label: String
    public let url: URL
    public let state: SkillEntryState
    public let detail: String?

    public init(label: String, url: URL, state: SkillEntryState, detail: String? = nil) {
        self.label = label
        self.url = url
        self.state = state
        self.detail = detail
    }
}

public struct FmgrSkillStatus: Equatable, Sendable {
    public let canonical: SkillLocationStatus
    public let links: [SkillLocationStatus]

    public init(canonical: SkillLocationStatus, links: [SkillLocationStatus]) {
        self.canonical = canonical
        self.links = links
    }
}

public struct FmgrSkillOperationResult: Equatable, Sendable {
    public let canonicalURL: URL
    public let canonicalInstalled: Bool
    public let linkedURLs: [URL]
    public let removedURLs: [URL]
    public let skippedAgents: [String]
    public let warnings: [String]

    public init(
        canonicalURL: URL,
        canonicalInstalled: Bool = true,
        linkedURLs: [URL] = [],
        removedURLs: [URL] = [],
        skippedAgents: [String] = [],
        warnings: [String] = []
    ) {
        self.canonicalURL = canonicalURL
        self.canonicalInstalled = canonicalInstalled
        self.linkedURLs = linkedURLs
        self.removedURLs = removedURLs
        self.skippedAgents = skippedAgents
        self.warnings = warnings
    }
}

public enum FmgrSkillInstaller {
    private static let stubMarker = "fmgr-stub:"
    private static let agentTargets: [(dirName: String, label: String)] = [
        (".claude", "Claude Code"),
        (".gemini", "Gemini / Antigravity"),
    ]

    public static let stubContent = """
    ---
    name: fmgr
    description: Open folders or files in the fmgr macOS file manager, manage workspaces, bookmarks, and tabs, and inspect the user's current selection via the fmgr CLI.
    metadata:
      fmgr-stub: "1"
    ---
    <!-- Installed by "fmgr skill setup". Remove it with "fmgr skill remove". -->

    Run `fmgr skill show` and follow the guide it prints. The guide comes from
    the installed fmgr CLI, so it describes the commands available in that version.

    If `fmgr` is not on `PATH`, check `/Applications/fmgr.app/Contents/MacOS/fmgr`
    or ask the user to link it (`make install-cli`).
    """

    public static let skillGuideText = """
    # fmgr CLI Guide for AI Agents

    Use shell tools (`ls`, `rg`, `fd`, `stat`) for file listing, search, and metadata.
    Use `fmgr` only to show files or folders to the user, manage workspaces/bookmarks/tabs,
    or read the user's current GUI window context.

    ## Binary fallback

    If `fmgr` is not on `PATH`, call `/Applications/fmgr.app/Contents/MacOS/fmgr`
    (or ask the user to run `make install-cli` to link `~/.local/bin/fmgr`).

    ## Errors

    Failures exit 1 with a message on stderr. With `--json`, stdout is `{"error":"<message>"}` instead of data, so check the exit code first.

    ## Show paths to the user

    - `fmgr -n <path>` — open `<path>` in a new tab (prefer `-n` so you don't replace the user's current tab).
      Passing a file path opens its parent folder with that file pre-selected.
    - `fmgr -n <path> --from <agent> --note "<memo>"` — also record sender and memo in the user's RX Inbox.
    - `fmgr -s <path>` — open `<path>` in the opposite split pane.
    - `fmgr select -n <path>...` — select several items of one folder together (`-0 -` reads NUL-delimited paths from stdin).
    - `fmgr <path>` — replace the active tab's directory (use only when asked).

    ## Read live GUI context (never launches GUI; exits 1 if not running)

    - `fmgr current --json` — active workspace, pane paths, and selected paths.
    - `fmgr sel --json` — selected paths as a JSON array (`fmgr sel --null` / `-0` for `xargs -0`).

    ## Compare folders

    - `fmgr diff [-r] <dirA> <dirB> --json` — compare two folders (`-r` includes subfolders). Always pass `--json`:
      without `--json` or `-r` it opens Compare Mode in the GUI. With `-r`, check `truncated` before trusting the result.

    ## Navigate context

    - `fmgr j <query>` — print top frecency/bookmark match (`--list`, `--open`, `-n N`).
    - `fmgr ws [list] [--json]` — list workspaces (`switch`, `new`, `rename`, `badge`, `rm`).
    - `fmgr bm [list] [--mark <tag>|--section <name>] [--ws <target> [--ws-exact]] [--details] [--json]` — list bookmarks; `--details` adds mark, color, label, and section (`add [--label <text|clear>] [path]`, `rm [path]`). Add `--ws <target>` (`--ws-exact` to forbid substring match) to avoid switching workspaces, `--mark <tag>` for a single-list status dot, or `--section <name>` to scope to one section.
    - Working-folder lifecycle: autonomously run `fmgr bm add --mark active [--color <preset|#RRGGBB>] <dir>` when actively working in a folder and `fmgr bm rm --mark active <dir>` when finished; pre-existing manual bookmarks are preserved (only the dot is cleared).
    - `fmgr tabs [--all] [--json]` — list open tabs (`tab pin|reset|close`, `reopen`).
    - `fmgr recent [-n N] [--json]` — list recent visited folders.

    Avoid destructive management commands (`ws rm`, `tab close`, `bm rm`) unless the user asked for them, except the `--mark` lifecycle above.
    """

    /// Shown when `isCLIAvailableOnPATH` finds nothing, which is normal for apps opened from Finder or the Dock.
    public static let cliPathNote =
        "Note: fmgr can’t read your shell PATH from here. Agents need the `fmgr` command, so check it with `fmgr --version` in Terminal. If it isn’t found, use Link CLI in Settings and add ~/.local/bin to your PATH."

    public static func canonicalDir(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent(".agents/skills/fmgr", isDirectory: true)
    }

    public static func canonicalFile(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        canonicalDir(home: home).appendingPathComponent("SKILL.md", isDirectory: false)
    }

    public static func isCLIAvailableOnPATH(envPATH: String? = ProcessInfo.processInfo.environment["PATH"]) -> Bool {
        guard let envPATH, !envPATH.isEmpty else { return false }
        let fm = FileManager.default
        for dir in envPATH.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(dir), isDirectory: true).appendingPathComponent("fmgr").path
            if fm.isExecutableFile(atPath: candidate) { return true }
        }
        return false
    }

    public static func setup(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) throws -> FmgrSkillOperationResult {
        let dir = canonicalDir(home: home)
        let skillFile = canonicalFile(home: home)
        var warnings: [String] = []
        var linked: [URL] = []
        var skipped: [String] = []

        switch canonicalState(dir: dir, skillFile: skillFile, fileManager: fileManager) {
        case .conflict:
            warnings.append("Skipped \(skillFile.path): existing path is not an fmgr-managed skill stub.")
            return FmgrSkillOperationResult(canonicalURL: skillFile, canonicalInstalled: false, warnings: warnings)
        case .missing, .installed:
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = Data((stubContent + "\n").utf8)
            try data.write(to: skillFile, options: .atomic)
        }

        for target in agentTargets {
            let agentRoot = home.appendingPathComponent(target.dirName, isDirectory: true)
            let linkURL = agentRoot.appendingPathComponent("skills/fmgr", isDirectory: false)
            if symlinkMatches(linkURL: linkURL, expectedTarget: dir, fileManager: fileManager) {
                linked.append(linkURL)
                continue
            }
            if entryExistsIncludingBrokenSymlink(at: linkURL, fileManager: fileManager) {
                warnings.append("Skipped \(linkURL.path): existing entry is not a symlink to \(dir.path).")
                continue
            }
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: agentRoot.path, isDirectory: &isDir), isDir.boolValue else {
                skipped.append(target.label)
                continue
            }
            let skillsDir = agentRoot.appendingPathComponent("skills", isDirectory: true)
            try fileManager.createDirectory(at: skillsDir, withIntermediateDirectories: true)
            try fileManager.createSymbolicLink(atPath: linkURL.path, withDestinationPath: dir.path)
            linked.append(linkURL)
        }

        return FmgrSkillOperationResult(
            canonicalURL: skillFile,
            canonicalInstalled: true,
            linkedURLs: linked,
            skippedAgents: skipped,
            warnings: warnings
        )
    }

    public static func status(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> FmgrSkillStatus {
        let dir = canonicalDir(home: home)
        let skillFile = canonicalFile(home: home)
        let canonState = canonicalState(dir: dir, skillFile: skillFile, fileManager: fileManager)
        let canonDetail: String? = (canonState == .conflict) ? "not an fmgr-managed stub" : nil
        let canonical = SkillLocationStatus(label: "Canonical", url: skillFile, state: canonState, detail: canonDetail)

        let links = agentTargets.map { target -> SkillLocationStatus in
            let agentRoot = home.appendingPathComponent(target.dirName, isDirectory: true)
            let linkURL = agentRoot.appendingPathComponent("skills/fmgr", isDirectory: false)
            if symlinkMatches(linkURL: linkURL, expectedTarget: dir, fileManager: fileManager) {
                return SkillLocationStatus(label: target.label, url: linkURL, state: .installed, detail: "-> \(dir.path)")
            }
            if entryExistsIncludingBrokenSymlink(at: linkURL, fileManager: fileManager) {
                return SkillLocationStatus(label: target.label, url: linkURL, state: .conflict, detail: "unrelated entry exists")
            }
            var isDir: ObjCBool = false
            let hasAgentDir = fileManager.fileExists(atPath: agentRoot.path, isDirectory: &isDir) && isDir.boolValue
            let detail = hasAgentDir ? "not linked" : "agent directory not found"
            return SkillLocationStatus(label: target.label, url: linkURL, state: .missing, detail: detail)
        }
        return FmgrSkillStatus(canonical: canonical, links: links)
    }

    public static func remove(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) throws -> FmgrSkillOperationResult {
        let dir = canonicalDir(home: home)
        let skillFile = canonicalFile(home: home)
        var removed: [URL] = []
        var warnings: [String] = []

        for target in agentTargets {
            let linkURL = home.appendingPathComponent(target.dirName, isDirectory: true).appendingPathComponent("skills/fmgr", isDirectory: false)
            if symlinkMatches(linkURL: linkURL, expectedTarget: dir, fileManager: fileManager) {
                try fileManager.removeItem(at: linkURL)
                removed.append(linkURL)
            } else if entryExistsIncludingBrokenSymlink(at: linkURL, fileManager: fileManager) {
                warnings.append("Kept \(linkURL.path): not a symlink to \(dir.path).")
            }
        }

        switch canonicalState(dir: dir, skillFile: skillFile, fileManager: fileManager) {
        case .installed:
            try fileManager.removeItem(at: dir)
            removed.append(dir)
        case .conflict:
            warnings.append("Kept \(dir.path): not an fmgr-managed skill stub.")
        case .missing:
            break
        }

        return FmgrSkillOperationResult(canonicalURL: skillFile, canonicalInstalled: false, removedURLs: removed, warnings: warnings)
    }

    private static func canonicalState(dir: URL, skillFile: URL, fileManager: FileManager) -> SkillEntryState {
        guard entryExistsIncludingBrokenSymlink(at: dir, fileManager: fileManager) else { return .missing }
        guard let attrs = try? fileManager.attributesOfItem(atPath: dir.path),
              (attrs[.type] as? FileAttributeType) == .typeDirectory else {
            return .conflict
        }
        guard entryExistsIncludingBrokenSymlink(at: skillFile, fileManager: fileManager) else { return .missing }
        guard let content = try? String(contentsOf: skillFile, encoding: .utf8),
              content.contains(stubMarker) else {
            return .conflict
        }
        return .installed
    }

    private static func entryExistsIncludingBrokenSymlink(at url: URL, fileManager: FileManager) -> Bool {
        (try? fileManager.attributesOfItem(atPath: url.path)) != nil
    }

    private static func symlinkMatches(linkURL: URL, expectedTarget: URL, fileManager: FileManager) -> Bool {
        guard let rawDest = try? fileManager.destinationOfSymbolicLink(atPath: linkURL.path) else { return false }
        let resolvedDest: URL
        if rawDest.hasPrefix("/") {
            resolvedDest = URL(fileURLWithPath: rawDest)
        } else {
            resolvedDest = linkURL.deletingLastPathComponent().appendingPathComponent(rawDest)
        }
        return resolvedDest.standardizedFileURL.path == expectedTarget.standardizedFileURL.path
    }
}
