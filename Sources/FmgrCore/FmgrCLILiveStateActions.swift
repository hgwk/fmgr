import Foundation

/// Read-only live-state queries (`current`, `selection`) that never launch the GUI app.
enum FmgrCLILiveStateActions {
    private struct CurrentJSON: Codable {
        let running: Bool
        let pid: Int32
        let workspaceIndex: Int
        let workspaceName: String
        let workspaceBadge: String?
        let splitEnabled: Bool
        let activePane: PaneSide
        let leftPath: String?
        let rightPath: String?
        let activePath: String?
        let selectedPaths: [String]
        let updatedAt: Date
    }

    static func handleCurrent(json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        guard let snapshot = LiveStateStore.loadIfRunning(from: env.liveStateURL) else {
            if json {
                return FmgrCLIResult(exitCode: 1, stdout: FmgrCLIJSONFailure.payload(error: "fmgr is not running", running: false), stderr: "fmgr is not running\n")
            }
            return FmgrCLIResult(exitCode: 1, stderr: "fmgr is not running\n")
        }
        if env.isGUIRunning() {
            _ = env.sendRemote(RemoteCommand(action: .activityPing, summary: "current"))
        }
        if json {
            let payload = CurrentJSON(
                running: true,
                pid: snapshot.pid,
                workspaceIndex: snapshot.workspaceIndex,
                workspaceName: snapshot.workspaceName,
                workspaceBadge: snapshot.workspaceBadge,
                splitEnabled: snapshot.splitEnabled,
                activePane: snapshot.activePane,
                leftPath: snapshot.leftPath,
                rightPath: snapshot.rightPath,
                activePath: snapshot.activePath,
                selectedPaths: snapshot.selectedPaths,
                updatedAt: snapshot.updatedAt
            )
            return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(payload) + "\n")
        }

        let wsLabel = snapshot.workspaceBadge.map { "\($0) \(snapshot.workspaceName)" } ?? snapshot.workspaceName
        var lines = [
            "Workspace: \(snapshot.workspaceIndex + 1). \(wsLabel)",
            "Active pane: \(snapshot.activePane.rawValue)\(snapshot.splitEnabled ? " (split)" : "")",
        ]
        if let left = snapshot.leftPath { lines.append("Left: \(left)") }
        if snapshot.splitEnabled, let right = snapshot.rightPath { lines.append("Right: \(right)") }
        if snapshot.selectedPaths.isEmpty {
            lines.append("Selected: 0")
        } else {
            lines.append("Selected (\(snapshot.selectedPaths.count)):")
            lines.append(contentsOf: snapshot.selectedPaths.map { "  \($0)" })
        }
        return FmgrCLIResult(exitCode: 0, stdout: lines.joined(separator: "\n") + "\n")
    }

    static func handleSelection(nullDelimited: Bool, json: Bool, env: FmgrCLIEnvironment) throws -> FmgrCLIResult {
        guard let snapshot = LiveStateStore.loadIfRunning(from: env.liveStateURL) else {
            return FmgrCLIResult(exitCode: 1, stderr: "fmgr is not running\n")
        }
        if env.isGUIRunning() {
            _ = env.sendRemote(RemoteCommand(action: .activityPing, summary: "selection"))
        }
        let paths = snapshot.selectedPaths
        if json {
            return FmgrCLIResult(exitCode: 0, stdout: try encodeJSON(paths) + "\n")
        }
        if nullDelimited {
            return FmgrCLIResult(exitCode: 0, stdout: paths.isEmpty ? "" : paths.joined(separator: "\0") + "\0")
        }
        return FmgrCLIResult(exitCode: 0, stdout: paths.isEmpty ? "" : paths.joined(separator: "\n") + "\n")
    }

    private static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
}
