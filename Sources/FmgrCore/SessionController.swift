import Foundation

@MainActor
public final class SessionController {
    public private(set) var snapshot: SessionSnapshot
    public var onChange: (() -> Void)?

    let store: SessionStore?; public let persistsToDisk: Bool
    private let saveDebounceSeconds: TimeInterval
    private var pendingSave: DispatchWorkItem?

    public init(
        snapshot: SessionSnapshot? = nil,
        store: SessionStore? = nil,
        homePath: String = NSHomeDirectory(),
        saveDebounceSeconds: TimeInterval = 0.35,
        persistsToDisk: Bool = true
    ) {
        self.store = store
        self.persistsToDisk = persistsToDisk
        self.saveDebounceSeconds = saveDebounceSeconds
        if let snapshot {
            self.snapshot = snapshot
        } else if let loaded = store?.load() {
            self.snapshot = loaded
        } else {
            self.snapshot = Self.defaultSnapshot(homePath: homePath)
        }
    }

    public nonisolated static func defaultSnapshot(homePath: String = NSHomeDirectory()) -> SessionSnapshot {
        let home = DirectoryHistory.normalize(homePath)
        let left = PaneState(tabs: [TabState(path: home)])
        let right = PaneState(tabs: [TabState(path: home)])
        var pinned: [String] = [home]
        for candidate in ["Desktop", "Documents", "Downloads"] {
            let full = DirectoryHistory.normalize((home as NSString).appendingPathComponent(candidate))
            if FileManager.default.fileExists(atPath: full) {
                pinned.append(full)
            }
        }
        let workspace = WorkspaceState(
            name: "Main",
            leftPane: left,
            rightPane: right,
            splitEnabled: false,
            splitRatio: 0.5,
            activePane: .left,
            pinnedFolders: pinned
        )
        var history = VisitHistory()
        history.recordVisit(path: home)
        return SessionSnapshot(
            workspaces: [workspace],
            activeWorkspaceID: workspace.id,
            visitHistory: history
        )
    }

    public var activeWorkspaceIndex: Int {
        snapshot.workspaces.firstIndex(where: { $0.id == snapshot.activeWorkspaceID }) ?? 0
    }

    public var activeWorkspace: WorkspaceState {
        snapshot.workspaces[activeWorkspaceIndex]
    }

    public func pane(for side: PaneSide) -> PaneState {
        activeWorkspace.pane(for: side)
    }

    public var activePaneSide: PaneSide {
        activeWorkspace.activePane
    }

    public func activeTab(in side: PaneSide? = nil) -> TabState? {
        pane(for: side ?? activePaneSide).activeTab
    }

    func mutateSnapshot(_ body: (inout SessionSnapshot) -> Void) {
        body(&snapshot)
    }

    func mutateWorkspace(_ body: (inout WorkspaceState) -> Void) {
        let idx = activeWorkspaceIndex
        body(&snapshot.workspaces[idx])
        didMutate()
    }

    func didMutate() {
        scheduleSave()
        onChange?()
    }

    public func scheduleSave() {
        guard persistsToDisk, store != nil else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + saveDebounceSeconds, execute: work)
    }

    public func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        guard persistsToDisk, let store else { return }
        do {
            try store.save(snapshot)
        } catch {
            FileHandle.standardError.write(Data("fmgr: failed to save session: \(error.localizedDescription)\n".utf8))
        }
    }

    // MARK: - Workspace Management

    public func selectWorkspace(id: UUID) {
        guard snapshot.activeWorkspaceID != id,
              snapshot.workspaces.contains(where: { $0.id == id }) else { return }
        snapshot.activeWorkspaceID = id
        didMutate()
    }

    @discardableResult
    public func selectWorkspace(atIndex index: Int) -> Bool {
        guard snapshot.workspaces.indices.contains(index) else { return false }
        selectWorkspace(id: snapshot.workspaces[index].id)
        return true
    }

    @discardableResult
    public func createWorkspace(name: String, initialPath: String? = nil, badge: String? = nil) -> WorkspaceState {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "Workspace \(snapshot.workspaces.count + 1)" : trimmed
        let startPath = DirectoryHistory.normalize(
            initialPath ?? activeTab()?.currentPath ?? NSHomeDirectory()
        )
        let workspace = WorkspaceState(
            name: finalName,
            badge: badge,
            leftPane: PaneState(tabs: [TabState(path: startPath)]),
            rightPane: PaneState(tabs: [TabState(path: startPath)]),
            splitEnabled: false,
            splitRatio: 0.5,
            activePane: .left,
            pinnedFolders: [startPath]
        )
        snapshot.workspaces.append(workspace)
        snapshot.activeWorkspaceID = workspace.id
        snapshot.visitHistory.recordVisit(path: startPath)
        didMutate()
        return workspace
    }

    public func renameWorkspace(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = snapshot.workspaces.firstIndex(where: { $0.id == id }) else { return }
        snapshot.workspaces[idx].name = trimmed
        didMutate()
    }

    public func setWorkspaceBadge(id: UUID, badge: String?) {
        guard let idx = snapshot.workspaces.firstIndex(where: { $0.id == id }) else { return }
        let normalized = WorkspaceState.normalizeBadge(badge)
        guard snapshot.workspaces[idx].badge != normalized else { return }
        snapshot.workspaces[idx].badge = normalized
        didMutate()
    }

    @discardableResult
    public func deleteWorkspace(id: UUID) -> Bool {
        guard snapshot.workspaces.count > 1,
              let idx = snapshot.workspaces.firstIndex(where: { $0.id == id }) else {
            return false
        }
        snapshot.workspaces.remove(at: idx)
        if snapshot.activeWorkspaceID == id {
            let nextIdx = min(idx, snapshot.workspaces.count - 1)
            snapshot.activeWorkspaceID = snapshot.workspaces[nextIdx].id
        }
        didMutate()
        return true
    }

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
        snapshot.workspaces[activeWorkspaceIndex].splitRatio = clamped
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
        snapshot.isInspectorVisible = visible
        scheduleSave()
    }

    public func toggleInspector() {
        snapshot.isInspectorVisible = !isInspectorVisible
        didMutate()
    }

    public var isBookmarksBarVisible: Bool {
        snapshot.isBookmarksBarVisible ?? true
    }

    public func setBookmarksBarVisible(_ visible: Bool) {
        guard isBookmarksBarVisible != visible || snapshot.isBookmarksBarVisible == nil else { return }
        snapshot.isBookmarksBarVisible = visible
        scheduleSave()
    }

    public func toggleBookmarksBar() {
        snapshot.isBookmarksBarVisible = !isBookmarksBarVisible
        didMutate()
    }

    public var isSidebarVisible: Bool {
        snapshot.isSidebarVisible ?? true
    }

    public func setSidebarVisible(_ visible: Bool) {
        guard isSidebarVisible != visible || snapshot.isSidebarVisible == nil else { return }
        snapshot.isSidebarVisible = visible
        scheduleSave()
    }

    public func toggleSidebar() {
        snapshot.isSidebarVisible = !isSidebarVisible
        didMutate()
    }

    public var isLocationsCollapsed: Bool {
        snapshot.isLocationsCollapsed ?? false
    }

    public func toggleLocationsCollapsed() {
        snapshot.isLocationsCollapsed = !isLocationsCollapsed
        didMutate()
    }

    public var isFoldingSidecars: Bool {
        snapshot.foldSidecars ?? false
    }

    public func toggleFoldSidecars() {
        snapshot.foldSidecars = !isFoldingSidecars
        didMutate()
    }

    public var isFoldingOlderVersions: Bool {
        snapshot.foldOlderVersions ?? false
    }

    public func toggleFoldOlderVersions() {
        snapshot.foldOlderVersions = !isFoldingOlderVersions
        didMutate()
    }

    public func clearVisitHistory() {
        snapshot.visitHistory.clear()
        didMutate()
    }

    public func setWindowFrame(_ frame: WindowFrameRecord) {
        snapshot.windowFrame = frame
        scheduleSave()
    }
}
