import Foundation

/// Bookmark changes in a workspace other than the active one (`fmgr bm add|rm --ws`).
/// The active workspace never changes.
extension SessionController {
    /// Bookmarks `path` in the workspace `id`; false when it is already there or the workspace is gone.
    @discardableResult
    public func addBookmark(_ path: String, toWorkspace id: UUID) -> Bool {
        changeBookmarks(inWorkspace: id) { $0.addBookmark(path) }
    }

    /// Removes the bookmark `path` from the workspace `id`; false when it is not there or the workspace is gone.
    @discardableResult
    public func removeBookmark(_ path: String, fromWorkspace id: UUID) -> Bool {
        changeBookmarks(inWorkspace: id) { $0.removeBookmark(path) }
    }

    /// Adds or moves `path` into `section` in the active workspace (or `id` when given) without switching workspaces.
    @discardableResult
    public func addBookmark(_ path: String, toSection section: String, inWorkspace id: UUID? = nil) -> Bool {
        changeBookmarks(inWorkspace: id ?? activeWorkspace.id) { $0.addBookmark(path, toSection: section) }
    }

    /// Removes `path` from `section` only when assigned there, without switching workspaces.
    @discardableResult
    public func removeBookmark(_ path: String, fromSection section: String, inWorkspace id: UUID? = nil) -> Bool {
        changeBookmarks(inWorkspace: id ?? activeWorkspace.id) { $0.removeBookmark(path, fromSection: section) }
    }

    /// Adds or tags `path` with `mark` without switching workspaces. Preserves manual ownership.
    @discardableResult
    public func addBookmark(_ path: String, mark: String, inWorkspace id: UUID? = nil) -> Bool {
        changeBookmarks(inWorkspace: id ?? activeWorkspace.id) { $0.addBookmark(path, mark: mark) }
    }

    /// Clears `mark` from `path`, deleting the bookmark only if it was auto-added.
    @discardableResult
    public func removeBookmark(_ path: String, withMark mark: String, inWorkspace id: UUID? = nil) -> Bool {
        changeBookmarks(inWorkspace: id ?? activeWorkspace.id) { $0.removeBookmark(path, withMark: mark) }
    }

    /// The workspace a remote command names: its UUID (as the CLI sends it), else `ws switch` matching.
    public func workspaceID(forTarget target: String?) -> UUID? {
        guard let target else { return nil }
        let workspaces = snapshot.workspaces
        if let id = UUID(uuidString: target), workspaces.contains(where: { $0.id == id }) { return id }
        return FmgrCLIRunner.findWorkspaceIndex(query: target, in: workspaces).map { workspaces[$0].id }
    }

    private func changeBookmarks(inWorkspace id: UUID, _ body: (inout WorkspaceState) -> Bool) -> Bool {
        guard let idx = snapshot.workspaces.firstIndex(where: { $0.id == id }) else { return false }
        var changed = false
        mutateSnapshot { changed = body(&$0.workspaces[idx]) }
        if changed { didMutate() }
        return changed
    }
}
