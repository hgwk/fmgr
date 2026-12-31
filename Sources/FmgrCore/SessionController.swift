import Foundation

@MainActor
public final class SessionController {
    public private(set) var snapshot: SessionSnapshot
    public var onChange: (() -> Void)?
    /// `View → Sync Navigation`: in memory only, off for every new session.
    public internal(set) var isSyncNavigationEnabled = false
    /// Called with the pane that stayed where it was because it has no matching folder.
    public var onSyncNavigationMismatch: ((PaneSide) -> Void)?

    let store: SessionStore?; public let persistsToDisk: Bool
    private let saveDebounceSeconds: TimeInterval
    private var pendingSave: DispatchWorkItem?

    /// Selected paths a pane shows for the given tab, or `nil` while it shows something else.
    public var liveSelectionProviders: [PaneSide: (TabState) -> [String]?] = [:]
    var selectionMemories: [UUID: FolderSelectionMemory] = [:]
    var restoredSelections: [UUID: [String]] = [:]

    public init(
        snapshot: SessionSnapshot? = nil,
        store: SessionStore? = nil,
        homePath: String = NSHomeDirectory(),
        saveDebounceSeconds: TimeInterval = 0.35,
        persistsToDisk: Bool = true
    ) {
        self.store = store
        self.saveDebounceSeconds = saveDebounceSeconds
        var canPersist = persistsToDisk
        if let snapshot {
            self.snapshot = snapshot
        } else {
            switch store?.loadResult() {
            case let .loaded(loaded)?:
                self.snapshot = loaded
            case let .corrupt(error)?:
                if persistsToDisk, let store { canPersist = Self.preserveCorruptSession(in: store, error: error) }
                self.snapshot = Self.defaultSnapshot(homePath: homePath)
            case .missing?, nil:
                self.snapshot = Self.defaultSnapshot(homePath: homePath)
            }
        }
        self.persistsToDisk = canPersist
    }

    /// Returns whether saving is safe; if the file cannot be moved aside, saving stays off so it is never overwritten.
    private static func preserveCorruptSession(in store: SessionStore, error: any Error) -> Bool {
        do {
            let backup = try store.moveCorruptFileAside()
            FileHandle.standardError.write(Data("fmgr: unreadable session moved to \(backup.path): \(error.localizedDescription)\n".utf8))
            return true
        } catch let moveError {
            FileHandle.standardError.write(Data("fmgr: unreadable session kept at \(store.fileURL.path), changes will not be saved: \(moveError.localizedDescription)\n".utf8))
            return false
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
}
