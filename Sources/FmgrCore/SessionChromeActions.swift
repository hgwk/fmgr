import Foundation

extension SessionController {
    // MARK: - Split & Window

    public func setSplitEnabled(_ enabled: Bool) {
        mutateWorkspace { ws in
            ws.splitEnabled = enabled
            if !enabled {
                ws.activePane = .left
            }
        }
    }

    public func toggleSplit() {
        setSplitEnabled(!activeWorkspace.splitEnabled)
    }

    public func setSplitRatio(_ ratio: Double) {
        let clamped = WorkspaceState.clampRatio(ratio)
        guard abs(activeWorkspace.splitRatio - clamped) > 0.002 else { return }
        let idx = activeWorkspaceIndex
        mutateSnapshot { $0.workspaces[idx].splitRatio = clamped }
        scheduleSave()
    }

    public func setActivePane(_ side: PaneSide) {
        guard activeWorkspace.activePane != side else { return }
        mutateWorkspace { ws in
            if side == .right && !ws.splitEnabled {
                ws.splitEnabled = true
            }
            ws.activePane = side
        }
    }

    public var isInspectorVisible: Bool {
        snapshot.isInspectorVisible ?? true
    }

    public func setInspectorVisible(_ visible: Bool) {
        guard isInspectorVisible != visible || snapshot.isInspectorVisible == nil else { return }
        mutateSnapshot { $0.isInspectorVisible = visible }
        scheduleSave()
    }

    public func toggleInspector() {
        let next = !isInspectorVisible
        mutateSnapshot { $0.isInspectorVisible = next }
        didMutate()
    }

    public var isBookmarksBarVisible: Bool {
        snapshot.isBookmarksBarVisible ?? true
    }

    public func setBookmarksBarVisible(_ visible: Bool) {
        guard isBookmarksBarVisible != visible || snapshot.isBookmarksBarVisible == nil else { return }
        mutateSnapshot { $0.isBookmarksBarVisible = visible }
        scheduleSave()
    }

    public func toggleBookmarksBar() {
        let next = !isBookmarksBarVisible
        mutateSnapshot { $0.isBookmarksBarVisible = next }
        didMutate()
    }

    public var isSidebarVisible: Bool {
        snapshot.isSidebarVisible ?? true
    }

    public func setSidebarVisible(_ visible: Bool) {
        guard isSidebarVisible != visible || snapshot.isSidebarVisible == nil else { return }
        mutateSnapshot { $0.isSidebarVisible = visible }
        scheduleSave()
    }

    public func toggleSidebar() {
        let next = !isSidebarVisible
        mutateSnapshot { $0.isSidebarVisible = next }
        didMutate()
    }

    public var isLocationsCollapsed: Bool {
        snapshot.isLocationsCollapsed ?? false
    }

    public func toggleLocationsCollapsed() {
        let next = !isLocationsCollapsed
        mutateSnapshot { $0.isLocationsCollapsed = next }
        didMutate()
    }

    public var isFoldingSidecars: Bool {
        snapshot.foldSidecars ?? false
    }

    public func toggleFoldSidecars() {
        let next = !isFoldingSidecars
        mutateSnapshot { $0.foldSidecars = next }
        didMutate()
    }

    public var isFoldingOlderVersions: Bool {
        snapshot.foldOlderVersions ?? false
    }

    public func toggleFoldOlderVersions() {
        let next = !isFoldingOlderVersions
        mutateSnapshot { $0.foldOlderVersions = next }
        didMutate()
    }

    public func clearVisitHistory() {
        mutateSnapshot { $0.visitHistory.clear() }
        didMutate()
    }

    public func setWindowFrame(_ frame: WindowFrameRecord) {
        mutateSnapshot { $0.windowFrame = frame }
        scheduleSave()
    }
}
