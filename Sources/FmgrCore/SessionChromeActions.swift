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

    /// Saves clamped panel widths; `nil`, non-finite, and non-positive values leave the stored width unchanged.
    public func setPanelWidths(sidebar: Double? = nil, inspector: Double? = nil) {
        let nextSidebar = PaneProportionCalculator.validSidebarWidth(sidebar) ?? snapshot.sidebarWidth
        let nextInspector = PaneProportionCalculator.validInspectorWidth(inspector) ?? snapshot.inspectorWidth
        guard nextSidebar != snapshot.sidebarWidth || nextInspector != snapshot.inspectorWidth else { return }
        mutateSnapshot {
            $0.sidebarWidth = nextSidebar
            $0.inspectorWidth = nextInspector
        }
        scheduleSave()
    }
}

extension PaneProportionCalculator {
    public static func validSidebarWidth(_ width: Double?) -> Double? {
        validWidth(width, in: minSidebarWidth...maxSidebarWidth)
    }

    public static func validInspectorWidth(_ width: Double?) -> Double? {
        validWidth(width, in: minInspectorWidth...maxInspectorWidth)
    }

    /// Saved widths where valid, `1:8:1` defaults otherwise, shrunk so main keeps `mainFloor`.
    /// Panels give up width above their minimums first and go below them only when the window is too narrow.
    public static func resolvePanelWidths(
        savedSidebar: Double?,
        savedInspector: Double?,
        availableWidth: Double,
        sidebarVisible: Bool,
        inspectorVisible: Bool,
        mainFloor: Double = minMainWidth
    ) -> (sidebar: Double, inspector: Double) {
        let available = availableWidth.isFinite ? max(0, availableWidth) : 0
        let share = max(1, (available * sideProportion).rounded())
        let sidebar = sidebarVisible ? validSidebarWidth(savedSidebar) ?? validSidebarWidth(share) ?? minSidebarWidth : 0
        let inspector = inspectorVisible ? validInspectorWidth(savedInspector) ?? validInspectorWidth(share) ?? minInspectorWidth : 0

        let budget = max(0, available - max(minMainWidth, mainFloor))
        guard sidebar + inspector > budget else { return (sidebar, inspector) }
        let sidebarMin = sidebarVisible ? minSidebarWidth : 0
        let inspectorMin = inspectorVisible ? minInspectorWidth : 0
        let minSum = sidebarMin + inspectorMin
        if budget <= minSum {
            let scale = budget / minSum
            return (sidebarMin * scale, inspectorMin * scale)
        }
        let scale = (budget - minSum) / (sidebar + inspector - minSum)
        return (sidebarMin + (sidebar - sidebarMin) * scale, inspectorMin + (inspector - inspectorMin) * scale)
    }

    private static func validWidth(_ width: Double?, in range: ClosedRange<Double>) -> Double? {
        guard let width, width.isFinite, width > 0 else { return nil }
        return min(max(width, range.lowerBound), range.upperBound)
    }
}
