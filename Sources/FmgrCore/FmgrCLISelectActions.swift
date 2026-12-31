import Foundation

public enum FmgrCLISelectSource: Equatable, Sendable {
    case paths([String])
    /// Paths piped in, separated by NUL (`-0 -`) or newlines (`-`).
    case standardInput(nullDelimited: Bool)
}

/// `fmgr select`: multi-selects items of one folder in the GUI.
enum FmgrCLISelectActions {
    static let usage = "Usage: fmgr select [-n] [-s] [--from S] [--note M] <path>... | [-0] -"
    private static let maxListedPaths = 10

    struct Target: Equatable {
        let folder: String
        let paths: [String]
        let missing: [String]
    }

    static func parseArgs(_ args: [String]) throws -> FmgrCLICommand {
        var newTab = false, split = false, nullDelimited = false, readsInput = false, optionsEnded = false
        var from: String?, note: String?, paths: [String] = []
        var idx = 0
        func value(for flag: String) throws -> String? {
            idx += 1
            guard idx < args.count else { throw FmgrCLIError.missingValue(flag) }
            let trimmed = args[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        while idx < args.count {
            let arg = args[idx]
            if optionsEnded {
                paths.append(arg)
            } else {
                switch arg {
                case "--": optionsEnded = true
                case "-": readsInput = true
                case "-0", "--null": nullDelimited = true
                case "-n", "--new-tab": newTab = true
                case "-s", "--split": split = true
                case "--from": from = try value(for: arg)
                case "--note": note = try value(for: arg)
                default:
                    if arg.hasPrefix("-") { throw FmgrCLIError.invalidArguments("Unknown option: \(arg)") }
                    paths.append(arg)
                }
            }
            idx += 1
        }
        if readsInput, !paths.isEmpty {
            throw FmgrCLIError.invalidArguments("Cannot combine '-' (standard input) with path arguments")
        }
        if nullDelimited, !readsInput {
            throw FmgrCLIError.invalidArguments("-0 reads paths from standard input; add '-' (e.g. fmgr select -0 -)")
        }
        guard readsInput || !paths.isEmpty else { throw FmgrCLIError.invalidArguments(usage) }
        let source: FmgrCLISelectSource = readsInput ? .standardInput(nullDelimited: nullDelimited) : .paths(paths)
        return .select(source: source, newTab: newTab, split: split, from: from, note: note)
    }

    /// Splits bytes rather than characters: Swift treats CR LF as one character, and names may end in CR.
    static func splitPaths(_ data: Data, nullDelimited: Bool) -> [String] {
        data.split(separator: nullDelimited ? 0 : 0x0A).map { String(decoding: $0, as: UTF8.self) }
    }

    static func resolveTarget(_ rawPaths: [String], cwd: String) throws -> Target {
        var seen = Set<String>(), existing: [String] = [], missing: [String] = []
        for raw in rawPaths where !raw.isEmpty {
            let path = resolve(raw, cwd: cwd)
            // Not `fileExists`, which follows links: a broken symlink is still listed and selectable.
            guard (try? FileManager.default.attributesOfItem(atPath: path)) != nil else {
                if seen.insert(SelectionPatternMatcher.canonicalPathKey(path)).inserted { missing.append(path) }
                continue
            }
            let listed = nameOnDisk(path)
            if seen.insert(SelectionPatternMatcher.canonicalPathKey(listed)).inserted { existing.append(listed) }
        }
        guard let first = existing.first else {
            throw FmgrCLIError.invalidArguments(missing.isEmpty ? "No paths to select" : "No existing paths to select:\n" + list(missing))
        }
        guard let folder = DirectoryHistory.parentPath(of: first) else {
            throw FmgrCLIError.invalidArguments("Cannot select / because it has no parent folder")
        }
        var parentsByKey: [String: String] = [:]
        for path in existing {
            let parent = DirectoryHistory.parentPath(of: path) ?? "/"
            parentsByKey[SelectionPatternMatcher.canonicalPathKey(parent)] = parent
        }
        guard parentsByKey.count > 1 else { return Target(folder: folder, paths: existing, missing: missing) }

        // One folder can be spelled two ways through a symlink, such as /tmp and /private/tmp.
        let realParents = Set(parentsByKey.values.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path })
        guard realParents.count == 1 else {
            throw FmgrCLIError.invalidArguments(
                "fmgr select requires all paths to share the same parent folder; found multiple folders:\n"
                    + list(parentsByKey.values.sorted())
            )
        }
        var rebasedKeys = Set<String>()
        let rebased = existing
            .map { (folder as NSString).appendingPathComponent(($0 as NSString).lastPathComponent) }
            .filter { rebasedKeys.insert(SelectionPatternMatcher.canonicalPathKey($0)).inserted }
        return Target(folder: folder, paths: rebased, missing: missing)
    }

    static func handle(
        source: FmgrCLISelectSource,
        newTab: Bool,
        split: Bool,
        from: String?,
        note: String?,
        env: FmgrCLIEnvironment,
        launchTimeoutSeconds: TimeInterval = 8
    ) throws -> FmgrCLIResult {
        let raw: [String]
        switch source {
        case let .paths(paths): raw = paths
        case let .standardInput(nullDelimited): raw = splitPaths(env.readStandardInput(), nullDelimited: nullDelimited)
        }
        let target = try resolveTarget(raw, cwd: env.currentDirectory)
        var warnings = target.missing.isEmpty ? "" : "fmgr: skipped missing paths:\n\(list(target.missing))\n"
        let count = target.paths.count
        let summary = "\(count) \(count == 1 ? "item" : "items") in \(target.folder)\n"
        func command(newTab: Bool, split: Bool) -> RemoteCommand {
            RemoteCommand(action: .selectPaths, path: target.folder, selectPaths: target.paths, newTab: newTab, split: split, from: from, note: note)
        }

        if env.isGUIRunning() {
            guard env.sendRemote(command(newTab: newTab, split: split)) else {
                return FmgrCLIResult(exitCode: 1, stderr: warnings + "fmgr: failed to deliver command to running app\n")
            }
            return FmgrCLIResult(exitCode: 0, stdout: "Sent select: \(summary)", stderr: warnings)
        }

        // Locked here, not around the whole command, so a slow pipe never holds the session lock.
        _ = try FmgrCLIOfflineActions.withSessionLock(env.store) {
            try FmgrCLIOfflineActions.open(path: target.folder, selectPath: target.paths[0], newTab: newTab, split: split, store: env.store)
        }
        let launchedAt = Date()
        let launched = env.launchGUI()
        // A saved tab holds one selected path, so the launched app gets the full set once it is listening.
        if count > 1 {
            guard launched, waitUntilListening(since: launchedAt, timeout: launchTimeoutSeconds, env: env),
                  env.sendRemote(command(newTab: false, split: false)) else {
                warnings += "fmgr: the app did not respond in time; only the first item will be selected. Run the command again once fmgr is open.\n"
                return FmgrCLIResult(exitCode: 1, stderr: warnings)
            }
        }
        return FmgrCLIResult(exitCode: 0, stdout: "Selected \(summary)", stderr: warnings)
    }

    /// The app publishes its live state only after it starts listening for commands.
    private static func waitUntilListening(since start: Date, timeout: TimeInterval, env: FmgrCLIEnvironment) -> Bool {
        repeat {
            // Saved dates have whole seconds, so allow for the lost fraction.
            if let state = LiveStateStore.loadIfRunning(from: env.liveStateURL),
               state.updatedAt.timeIntervalSince(start) > -1 { return true }
            usleep(50_000)
        } while Date().timeIntervalSince(start) < timeout
        return false
    }

    /// Unlike `FmgrCLICommand.resolvePath`, keeps names such as `~$report.docx` relative to `cwd`.
    private static func resolve(_ raw: String, cwd: String) -> String {
        if raw == "~" || raw.hasPrefix("~/") || raw.hasPrefix("/") { return DirectoryHistory.normalize(raw) }
        return DirectoryHistory.normalize((cwd as NSString).appendingPathComponent(raw))
    }

    /// Views match names exactly, but most volumes accept any letter case, so use the stored spelling.
    private static func nameOnDisk(_ path: String) -> String {
        let typed = (path as NSString).lastPathComponent
        guard let name = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.nameKey]).name, name != typed,
              name.precomposedStringWithCanonicalMapping.lowercased() == typed.precomposedStringWithCanonicalMapping.lowercased()
        else { return path }
        return ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(name)
    }

    private static func list(_ paths: [String]) -> String {
        let extra = paths.count - maxListedPaths
        return paths.prefix(maxListedPaths).map { "  \($0)" }.joined(separator: "\n") + (extra > 0 ? "\n  … and \(extra) more" : "")
    }
}
