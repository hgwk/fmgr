import Foundation

/// Pure CLI handlers for `fmgr skill <setup|status|remove|show>`. Never launches the GUI.
enum FmgrCLISkillActions {
    static func handle(_ subcommand: FmgrSkillSubcommand, env: FmgrCLIEnvironment) -> FmgrCLIResult {
        do {
            switch subcommand {
            case .show:
                return FmgrCLIResult(exitCode: 0, stdout: FmgrSkillInstaller.skillGuideText + "\n")
            case .status:
                let status = FmgrSkillInstaller.status(home: env.homeDirectory)
                var lines = [formatStatus(status.canonical)]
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

    private static func formatStatus(_ entry: SkillLocationStatus) -> String {
        let suffix = entry.detail.map { " (\($0))" } ?? ""
        return "\(entry.state.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)) \(entry.label): \(entry.url.path)\(suffix)"
    }
}
