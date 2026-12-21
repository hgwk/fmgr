import Foundation
import Testing
@testable import FmgrCore

@MainActor
struct BookmarkSectionTests {
    @Test func legacyWorkspaceWithoutSectionsDecodesAsUngrouped() throws {
        let controller = SessionController(homePath: "/tmp/home")
        controller.togglePinFolder("/tmp/a")
        let data = try JSONEncoder().encode(controller.snapshot.workspaces[0])
        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        object.removeValue(forKey: "bookmarkSectionOrder")
        object.removeValue(forKey: "bookmarkSectionByPath")
        let legacyData = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode(WorkspaceState.self, from: legacyData)
        let groups = decoded.groupedBookmarks()
        #expect(groups.count == 1)
        #expect(groups[0].title == nil)
        #expect(groups[0].paths.contains("/tmp/a"))
    }

    @Test func createRenameAndDeleteSectionNonDestructively() {
        let controller = SessionController(homePath: "/tmp/home")
        #expect(controller.createBookmarkSection(title: "  Work  ") == "Work")
        #expect(controller.createBookmarkSection(title: "work") == "Work") // case-insensitive dedup
        #expect(controller.activeWorkspace.groupedBookmarks().contains(where: { $0.title == "Work" && $0.paths.isEmpty }))

        let added = controller.addPinnedFolders(["/tmp/p1", "/tmp/p2", "/tmp/p1"], at: 0, toSection: "Work")
        #expect(added == 2)
        #expect(controller.activeWorkspace.groupedBookmarks().first(where: { $0.title == "Work" })?.paths == ["/tmp/p1", "/tmp/p2"])

        controller.renameBookmarkSection(from: "Work", to: "Projects")
        #expect(controller.activeWorkspace.bookmarkSectionOrder == ["Projects"])
        #expect(controller.activeWorkspace.groupedBookmarks().first(where: { $0.title == "Projects" })?.paths == ["/tmp/p1", "/tmp/p2"])

        // Deleting a section must keep all bookmarks (moving them back to ungrouped).
        controller.deleteBookmarkSection(title: "Projects")
        #expect(controller.activeWorkspace.bookmarkSectionOrder == nil)
        #expect(controller.activeWorkspace.pinnedFolders.contains("/tmp/p1"))
        #expect(controller.activeWorkspace.pinnedFolders.contains("/tmp/p2"))
    }

    @Test func moveBookmarkAcrossAndWithinSections() {
        let controller = SessionController(homePath: "/tmp/home")
        controller.createBookmarkSection(title: "A")
        controller.createBookmarkSection(title: "B")
        controller.addPinnedFolders(["/tmp/a1", "/tmp/a2"], at: 0, toSection: "A")
        controller.addPinnedFolders(["/tmp/b1"], at: 0, toSection: "B")

        controller.moveBookmark(path: "/tmp/a1", toSection: "B", atIndex: 0)
        #expect(controller.activeWorkspace.groupedBookmarks().first(where: { $0.title == "A" })?.paths == ["/tmp/a2"])
        #expect(controller.activeWorkspace.groupedBookmarks().first(where: { $0.title == "B" })?.paths == ["/tmp/a1", "/tmp/b1"])

        // Reorder within B: move /tmp/a1 past /tmp/b1.
        controller.moveBookmark(path: "/tmp/a1", toSection: "B", atIndex: 2)
        #expect(controller.activeWorkspace.groupedBookmarks().first(where: { $0.title == "B" })?.paths == ["/tmp/b1", "/tmp/a1"])

        // Move back to ungrouped.
        controller.moveBookmark(path: "/tmp/b1", toSection: nil, atIndex: 0)
        #expect(controller.activeWorkspace.groupedBookmarks().first(where: { $0.title == nil })?.paths.first == "/tmp/b1")
    }
}
