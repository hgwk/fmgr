import Foundation
import Testing
@testable import FmgrCore

@MainActor
struct SessionControllerTests {
    @Test func workspaceLifecycleAndLastWorkspaceGuard() {
        let controller = SessionController(homePath: "/tmp")
        let initialID = controller.activeWorkspace.id
        #expect(controller.snapshot.workspaces.count == 1)
        #expect(controller.deleteWorkspace(id: initialID) == false)

        let second = controller.createWorkspace(name: "Code", initialPath: "/tmp/code")
        #expect(controller.snapshot.workspaces.count == 2)
        #expect(controller.activeWorkspace.id == second.id)

        controller.renameWorkspace(id: second.id, to: "Projects")
        #expect(controller.activeWorkspace.name == "Projects")

        #expect(controller.selectWorkspace(atIndex: 0) == true)
        #expect(controller.activeWorkspace.id == initialID)
        #expect(controller.selectWorkspace(atIndex: 5) == false)

        #expect(controller.deleteWorkspace(id: second.id) == true)
        #expect(controller.snapshot.workspaces.count == 1)
    }

    @Test func closedTabStackCapsAt50AndReopensInOrder() {
        let controller = SessionController(homePath: "/tmp")
        for idx in 1...55 {
            let tab = controller.openTab(path: "/tmp/dir-\(idx)", in: .left)
            _ = controller.closeTab(id: tab.id, in: .left)
        }
        #expect(controller.activeWorkspace.closedTabs.count == WorkspaceState.maxClosedTabs)

        let reopened = controller.reopenClosedTab()
        #expect(reopened?.currentPath == "/tmp/dir-55")
        #expect(controller.activeTab(in: .left)?.currentPath == "/tmp/dir-55")
    }

    @Test func pinTabOrdersPinnedFirstAndPreservesState() {
        let controller = SessionController(homePath: "/tmp")
        let first = controller.openTab(path: "/tmp/a", in: .left)
        let second = controller.openTab(path: "/tmp/b", in: .left)
        controller.togglePinTab(id: second.id, in: .left)

        let pane = controller.pane(for: .left)
        #expect(pane.tabs.first?.id == second.id)
        #expect(pane.tabs.first?.isPinned == true)
        #expect(pane.tabs.contains(where: { $0.id == first.id && !$0.isPinned }))
    }

    @Test func splitRatioClampsAndNavigationRecordsVisitHistory() {
        let controller = SessionController(homePath: "/tmp")
        controller.toggleSplit()
        #expect(controller.activeWorkspace.splitEnabled == true)

        controller.setSplitRatio(0.99)
        #expect(controller.activeWorkspace.splitRatio == 0.85)
        controller.setSplitRatio(0.01)
        #expect(controller.activeWorkspace.splitRatio == 0.15)

        controller.navigate(to: "/tmp/notes", in: .left)
        controller.navigate(to: "/tmp/notes", in: .left)
        let visit = controller.snapshot.visitHistory.entries.first(where: { $0.path == "/tmp/notes" })
        #expect(visit?.count == 1) // same path ignored by history.visit, but visit recorded once per nav

        controller.setViewMode(.column, in: .left)
        controller.setSort(key: .size, ascending: false, in: .left)
        controller.toggleShowHidden(in: .left)

        let tab = controller.activeTab(in: .left)
        #expect(tab?.viewMode == .column)
        #expect(tab?.sortKey == .size)
        #expect(tab?.sortAscending == false)
        #expect(tab?.showHidden == true)

        let candidates = controller.jumpCandidates(query: "notes")
        #expect(candidates.first?.path == "/tmp/notes")
    }

    @Test func closeLastTabGuardAndFolderPinToggle() {
        let controller = SessionController(homePath: "/tmp")
        let onlyTab = controller.pane(for: .left).tabs[0]
        #expect(controller.closeTab(id: onlyTab.id, in: .left) == false)

        controller.togglePinFolder("/tmp/pinned-dir")
        #expect(controller.isFolderPinned("/tmp/pinned-dir") == true)
        controller.togglePinFolder("/tmp/pinned-dir")
        #expect(controller.isFolderPinned("/tmp/pinned-dir") == false)
    }

    @Test func recentFoldersExcludingPinnedLeavesHistoryAndQuickJumpIntact() {
        let controller = SessionController(homePath: "/tmp/home")
        controller.togglePinFolder("/tmp/pinned-a/")
        controller.navigate(to: "/tmp/pinned-a", in: .left)
        controller.navigate(to: "/tmp/recent-1", in: .left)
        controller.navigate(to: "/tmp/recent-2", in: .left)
        controller.navigate(to: "/tmp/recent-3", in: .left)

        let filtered = controller.recentFolders(limit: 2, excludingPinned: true)
        #expect(filtered.count == 2)
        #expect(!filtered.contains(where: { $0.path == "/tmp/pinned-a" || $0.path == "/tmp/home" }))

        let unfiltered = controller.recentFolders(limit: 10, excludingPinned: false)
        #expect(unfiltered.contains(where: { $0.path == "/tmp/pinned-a" }))

        let jump = controller.jumpCandidates(query: "pinned-a")
        #expect(jump.first?.path == "/tmp/pinned-a")
    }

    @Test func inspectorVisibilityDefaultsTrueAndPersists() throws {
        let controller = SessionController(homePath: "/tmp")
        #expect(controller.isInspectorVisible == true)
        controller.setInspectorVisible(false)
        #expect(controller.isInspectorVisible == false)
        controller.toggleInspector()
        #expect(controller.isInspectorVisible == true)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-legacy-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = SessionStore(fileURL: tempURL)
        try store.save(controller.snapshot)
        let loaded = store.load()
        #expect(loaded?.isInspectorVisible == true)
    }

    @Test func chromeVisibilityFlagsDefaultTrueAndPersist() throws {
        let controller = SessionController(homePath: "/tmp")
        #expect(controller.isBookmarksBarVisible == true)
        #expect(controller.isSidebarVisible == true)

        controller.toggleBookmarksBar()
        controller.toggleSidebar()
        #expect(controller.isBookmarksBarVisible == false)
        #expect(controller.isSidebarVisible == false)

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-chrome-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = SessionStore(fileURL: tempURL)
        try store.save(controller.snapshot)
        let loaded = store.load()
        #expect(loaded?.isBookmarksBarVisible == false)
        #expect(loaded?.isSidebarVisible == false)
    }

    @Test func moveTabStaysWithinGroupAndMatchesShortcutIndex() {
        let controller = SessionController(homePath: "/tmp/home")
        let p1 = controller.openTab(path: "/tmp/p1", in: .left)
        let p2 = controller.openTab(path: "/tmp/p2", in: .left)
        controller.togglePinTab(id: p1.id, in: .left)
        controller.togglePinTab(id: p2.id, in: .left)
        let r1 = controller.openTab(path: "/tmp/r1", in: .left)
        controller.selectTab(id: r1.id, in: .left)

        // Move p2 before p1 inside pinned group.
        #expect(controller.moveTab(id: p2.id, toIndex: 0, in: .left) == true)
        #expect(controller.pane(for: .left).tabs.prefix(2).map(\.id) == [p2.id, p1.id])
        #expect(controller.activeTab(in: .left)?.id == r1.id)

        // Attempting to drag a pinned tab into regular area clamps to pinned end.
        let r0 = controller.pane(for: .left).regularTabs[0]
        _ = controller.moveTab(id: p2.id, toIndex: 99, in: .left)
        #expect(controller.pane(for: .left).tabs.prefix(2).map(\.id) == [p1.id, p2.id])

        // Reorder regular tab before first regular tab (index 2, after 2 pinned tabs).
        #expect(controller.moveTab(id: r1.id, toIndex: 2, in: .left) == true)
        #expect(controller.pane(for: .left).regularTabs.map(\.id) == [r1.id, r0.id])

        // ⌘3 selects index 2 (r1), ⌘9 selects last (r0).
        #expect(controller.selectTab(atIndex: 2, in: .left) == true)
        #expect(controller.activeTab(in: .left)?.id == r1.id)
        #expect(controller.selectTab(atIndex: 8, in: .left, selectLast: true) == true)
        #expect(controller.activeTab(in: .left)?.id == r0.id)

        controller.togglePinFolder("/tmp/b1")
        controller.togglePinFolder("/tmp/b2")
        let before = controller.activeWorkspace.pinnedFolders
        controller.movePinnedFolder(fromIndex: before.count - 1, toIndex: 0)
        #expect(controller.activeWorkspace.pinnedFolders.first == "/tmp/b2")
    }

    @Test func pinTabTracksPinnedPathAndResetReturnsHome() {
        let controller = SessionController(homePath: "/tmp/home")
        let tab = controller.openTab(path: "/tmp/work", in: .left)
        controller.togglePinTab(id: tab.id, in: .left)
        #expect(controller.activeTab(in: .left)?.pinnedPath == "/tmp/work")
        #expect(controller.activeTab(in: .left)?.isAtPinnedHome == true)

        controller.navigate(to: "/tmp/work/sub", in: .left)
        let away = controller.activeTab(in: .left)
        #expect(away?.isPinned == true)
        #expect(away?.effectivePinnedPath == "/tmp/work")
        #expect(away?.isAtPinnedHome == false)

        controller.resetPinnedTab(id: tab.id, in: .left)
        #expect(controller.activeTab(in: .left)?.currentPath == "/tmp/work")
        #expect(controller.activeTab(in: .left)?.isAtPinnedHome == true)

        controller.togglePinTab(id: tab.id, in: .left)
        #expect(controller.activeTab(in: .left)?.isPinned == false)
        #expect(controller.activeTab(in: .left)?.pinnedPath == nil)
    }

    @Test func openLocationFromShortcutOpensNewTabWhenPinned() {
        let controller = SessionController(homePath: "/tmp/home")
        let pinnedTab = controller.activeTab(in: .left)!
        controller.togglePinTab(id: pinnedTab.id, in: .left)
        #expect(controller.pane(for: .left).tabs.count == 1)

        controller.openLocationFromShortcut(path: "/tmp/docs", in: .left)
        #expect(controller.pane(for: .left).tabs.count == 2)
        #expect(controller.activeTab(in: .left)?.isPinned == false)
        #expect(controller.activeTab(in: .left)?.currentPath == "/tmp/docs")
        #expect(controller.pane(for: .left).tabs.first(where: { $0.id == pinnedTab.id })?.currentPath == "/tmp/home")

        // When active tab is unpinned, shortcut navigates in place.
        controller.openLocationFromShortcut(path: "/tmp/music", in: .left)
        #expect(controller.pane(for: .left).tabs.count == 2)
        #expect(controller.activeTab(in: .left)?.currentPath == "/tmp/music")
    }

    @Test func legacyPinnedTabWithoutPinnedPathUsesCurrentPath() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "history": { "entries": ["/tmp/legacy"], "index": 0 },
          "selectedPath": null,
          "viewMode": "list",
          "sortKey": "name",
          "sortAscending": true,
          "showHidden": false,
          "isPinned": true
        }
        """
        let decoded = try JSONDecoder().decode(TabState.self, from: Data(json.utf8))
        #expect(decoded.pinnedPath == nil)
        #expect(decoded.effectivePinnedPath == "/tmp/legacy")
        #expect(decoded.isAtPinnedHome == true)
    }

    @Test func workspaceBadgeDefaultsNilTrimsClearsAndPersists() throws {
        let controller = SessionController(homePath: "/tmp")
        let id = controller.activeWorkspace.id
        #expect(controller.activeWorkspace.badge == nil)
        #expect(controller.activeWorkspace.displayBadge == nil)
        #expect(controller.activeWorkspace.displayTitle == "Main")

        controller.setWorkspaceBadge(id: id, badge: "  🚀  ")
        #expect(controller.activeWorkspace.badge == "🚀")
        #expect(controller.activeWorkspace.displayTitle == "🚀 Main")

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-badge-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = SessionStore(fileURL: tempURL)
        try store.save(controller.snapshot)
        let loaded = store.load()
        #expect(loaded?.workspaces.first?.badge == "🚀")

        controller.setWorkspaceBadge(id: id, badge: "   ")
        #expect(controller.activeWorkspace.badge == nil)
        #expect(controller.activeWorkspace.displayTitle == "Main")

        let created = controller.createWorkspace(name: "Lab", badge: "🧪")
        #expect(created.badge == "🧪")
        #expect(created.displayTitle == "🧪 Lab")
    }

    @Test func addPinnedFoldersDeduplicatesAndInsertsAtIndex() {
        let controller = SessionController(homePath: "/tmp/home")
        let initialCount = controller.activeWorkspace.pinnedFolders.count
        let added = controller.addPinnedFolders(["/tmp/a", "/tmp/b/", "/tmp/a", "/tmp/home"], at: 0)
        #expect(added == 2)
        #expect(controller.activeWorkspace.pinnedFolders.prefix(2) == ["/tmp/a", "/tmp/b"])
        #expect(controller.activeWorkspace.pinnedFolders.count == initialCount + 2)

        let addedAgain = controller.addPinnedFolders(["/tmp/b", "/tmp/c"], at: 1)
        #expect(addedAgain == 1)
        #expect(controller.activeWorkspace.pinnedFolders.prefix(3) == ["/tmp/a", "/tmp/c", "/tmp/b"])
    }
}
