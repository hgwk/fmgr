import Foundation

/// Pure CLI handlers for `fmgr skill <setup|status|remove|show>`. Never launches the GUI.
enum FmgrCLISkillActions {
    private struct StatusJSON: Encodable {
        struct Entry: Encodable {
            let label: String
            let path: String
            let state: String
            let detail: String?
        }
        let canonical: Entry
        let agents: [Entry]
    }

    static func handle(_ subcommand: FmgrSkillSubcommand, json: Bool = false, env: FmgrCLIEnvironment) -> FmgrCLIResult {
        do {
            switch subcommand {
            case .show:
                return FmgrCLIResult(exitCode: 0, stdout: FmgrSkillInstaller.skillGuideText + "\n")
            case .status:
                let status = FmgrSkillInstaller.status(home: env.homeDirectory)
                let outdated = status.canonical.state == .installed && isStubOutdated(at: status.canonical.url)
                if json { return FmgrCLIResult(exitCode: 0, stdout: try statusJSON(status, outdated: outdated)) }
                var lines = [formatStatus(status.canonical) + (outdated ? " (outdated; run fmgr skill setup)" : "")]
                lines.append(contentsOf: status.links.map(formatStatus))
                return FmgrCLIResult(exitCode: 0, stdout: lines.joined(separator: "\n") + "\n")
            case .setup:
                let result = try FmgrSkillInstaller.setup(home: env.homeDirectory)
                var out: [String] = []
                if result.canonicalInstalled {
                    out.append("installed \(result.canonicalURL.path)")
                }
                for link in result.linkedURLs {
                    out.append("linked    \(link.path)")
                }
                for skipped in result.skippedAgents {
                    out.append("skipped   \(skipped) (directory not found)")
                }
                let stderr = result.warnings.isEmpty ? "" : result.warnings.map { "fmgr: \($0)" }.joined(separator: "\n") + "\n"
                let exitCode: Int32 = result.canonicalInstalled ? 0 : 1
                return FmgrCLIResult(exitCode: exitCode, stdout: out.isEmpty ? "" : out.joined(separator: "\n") + "\n", stderr: stderr)
            case .remove:
                let result = try FmgrSkillInstaller.remove(home: env.homeDirectory)
                var out = result.removedURLs.map { "removed \($0.path)" }
                if out.isEmpty { out.append("nothing to remove") }
                let stderr = result.warnings.isEmpty ? "" : result.warnings.map { "fmgr: \($0)" }.joined(separator: "\n") + "\n"
                return FmgrCLIResult(exitCode: 0, stdout: out.joined(separator: "\n") + "\n", stderr: stderr)
            }
        } catch {
            return FmgrCLIResult(exitCode: 1, stderr: "fmgr: \(error.localizedDescription)\n")
        }
    }

    /// Agent entries link to the canonical stub, so an old stub makes every linked agent outdated.
    private static func statusJSON(_ status: FmgrSkillStatus, outdated: Bool) throws -> String {
        func entry(_ location: SkillLocationStatus) -> StatusJSON.Entry {
            let state = outdated && location.state == .installed ? "outdated" : location.state.rawValue
            return StatusJSON.Entry(label: location.label, path: location.url.path, state: state, detail: location.detail)
        }
        return try FmgrCLIRunner.encodeJSON(StatusJSON(canonical: entry(status.canonical), agents: status.links.map(entry))) + "\n"
    }

    private static func isStubOutdated(at url: URL) -> Bool {
        (try? String(contentsOf: url, encoding: .utf8)) != FmgrSkillInstaller.stubContent + "\n"
    }

    private static func formatStatus(_ entry: SkillLocationStatus) -> String {
        let suffix = entry.detail.map { " (\($0))" } ?? ""
        return "\(entry.state.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(entry.label): \(entry.url.path)\(suffix)"
    }
}
