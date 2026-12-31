import Foundation

extension SessionController {
    /// The setting is kept while the split is closed and takes effect again when it reopens.
    public func toggleSyncNavigation() {
        guard activeWorkspace.splitEnabled else { return }
        isSyncNavigationEnabled.toggle()
    }

    /// Call after the active tab in `side` moved from `oldPath`. The mirrored move itself never comes back here.
    func mirrorNavigation(from oldPath: String, in side: PaneSide) {
        guard isSyncNavigationEnabled, activeWorkspace.splitEnabled, side == activePaneSide,
              let newPath = activeTab(in: side)?.currentPath,
              let otherPath = activeTab(in: side.other)?.currentPath else { return }
        let outcome = SyncNavigationPlanner.plan(from: oldPath, to: newPath, otherPanePath: otherPath) {
            LocalFileSystemEngine().directoryExists(at: URL(fileURLWithPath: $0))
        }
        switch outcome {
        case .unrelated:
            break
        case .noMatch:
            onSyncNavigationMismatch?(side.other)
        case let .mirror(path):
            navigate(to: path, in: side.other, syncsOtherPane: false)
            if DirectoryHistory.parentPath(of: otherPath) == path { setSelectedPath(otherPath, in: side.other) }
        }
    }
}
