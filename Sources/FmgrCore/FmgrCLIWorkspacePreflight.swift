import Foundation

/// Checks a workspace target against the saved session before a command is posted to the running app,
/// which cannot report an unknown target back.
enum FmgrCLIWorkspacePreflight {
    /// Does nothing when the app is not running: offline commands resolve the target themselves.
    static func requireWorkspace(_ query: String, env: FmgrCLIEnvironment) throws {
        guard env.isGUIRunning() else { return }
        // The app saves shortly after a change, so `ws new Lab` followed by `ws switch Lab` needs a moment.
        let deadline = Date().addingTimeInterval(env.workspaceLookupTimeout)
        while true {
            // With no saved session yet there is nothing to check against.
            if case .missing = env.store.loadResult() { return }
            let workspaces = try FmgrCLIRunner.loadSnapshot(env.store).workspaces
            if FmgrCLIRunner.findWorkspaceIndex(query: query, in: workspaces) != nil { return }
            guard Date() < deadline else { throw FmgrCLIError.workspaceNotFound(query) }
            usleep(50_000)
        }
    }
}
