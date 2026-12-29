import Foundation

enum FmgrCLIDiffActions {
    static func parseDiffArgs(_ args: [String], cwd: String) throws -> FmgrCLICommand {
        var json = false
        var recursive = false
        var paths: [String] = []
        for arg in args {
            switch arg {
            case "--json": json = true
            case "-r", "--recursive": recursive = true
            default:
                if arg.hasPrefix("-") {
                    throw FmgrCLIError.invalidArguments("Unknown option: \(arg)")
                }
                paths.append(arg)
            }
        }
        guard paths.count == 2 else {
            throw FmgrCLIError.invalidArguments("Usage: fmgr diff [-r|--recursive] <dirA> <dirB> [--json]")
        }
        return .diff(
            leftPath: FmgrCLICommand.resolvePath(paths[0], relativeTo: cwd),
            rightPath: FmgrCLICommand.resolvePath(paths[1], relativeTo: cwd),
            recursive: recursive,
            json: json
        )
    }

    static func handleDiff(
        leftPath: String,
        rightPath: String,
        recursive: Bool,
        json: Bool,
        env: FmgrCLIEnvironment
    ) throws -> FmgrCLIResult {
        let engine = LocalFileSystemEngine()
        let leftNorm = DirectoryHistory.normalize(leftPath)
        let rightNorm = DirectoryHistory.normalize(rightPath)
        let leftURL = URL(fileURLWithPath: leftNorm)
        let rightURL = URL(fileURLWithPath: rightNorm)
        guard FileManager.default.fileExists(atPath: leftNorm) else { throw FmgrCLIError.pathNotFound(leftNorm) }
        guard engine.directoryExists(at: leftURL) else { throw FmgrCLIError.notADirectory(leftNorm) }
        guard FileManager.default.fileExists(atPath: rightNorm) else { throw FmgrCLIError.pathNotFound(rightNorm) }
        guard engine.directoryExists(at: rightURL) else { throw FmgrCLIError.notADirectory(rightNorm) }

        if recursive {
            let result = DirectoryDiffRecursive.compare(leftRoot: leftURL, rightRoot: rightURL)
            if env.isGUIRunning() {
                _ = env.sendRemote(RemoteCommand(action: .activityPing, summary: "diff -r"))
            }
            if json {
                return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(result.summary) + "\n")
            }
            var lines: [String] = [result.summary.compactText]
            if let reason = result.summary.truncationReason {
                lines.append("warning: truncated (\(reason))")
            }
            if result.summary.skippedCloudCount > 0 {
                lines.append("note: skipped hashing \(result.summary.skippedCloudCount) cloud-only item(s)")
            }
            for p in result.summary.leftOnly { lines.append("+L \(p)") }
            for p in result.summary.rightOnly { lines.append("+R \(p)") }
            for p in result.summary.leftNewer { lines.append("↑  \(p)") }
            for p in result.summary.rightNewer { lines.append("↓  \(p)") }
            for p in result.summary.different { lines.append("≠  \(p)") }
            return FmgrCLIResult(exitCode: 0, stdout: lines.joined(separator: "\n") + "\n")
        }

        let leftEntries = try engine.contents(of: leftURL, includeHidden: false)
        let rightEntries = try engine.contents(of: rightURL, includeHidden: false)
        let result = DirectoryDiff.compare(left: leftEntries, right: rightEntries)
        if json {
            if env.isGUIRunning() {
                _ = env.sendRemote(RemoteCommand(action: .activityPing, summary: "diff"))
            }
            return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(result.summary) + "\n")
        }
        if env.isGUIRunning() {
            guard env.sendRemote(RemoteCommand(action: .diff, path: leftNorm, secondaryPath: rightNorm)) else {
                return FmgrCLIResult(exitCode: 1, stderr: "fmgr: failed to deliver command to running app\n")
            }
        } else {
            try FmgrCLIOfflineActions.openSplit(leftPath: leftNorm, rightPath: rightNorm, store: env.store)
            _ = env.launchGUI()
        }
        return FmgrCLIResult(exitCode: 0, stdout: result.summary.compactText + "\n")
    }

    private static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
