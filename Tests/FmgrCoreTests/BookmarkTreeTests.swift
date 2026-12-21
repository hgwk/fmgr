import Foundation
import Testing
@testable import FmgrCore

@MainActor
struct BookmarkTreeTests {
    @Test func buildsWorksHierarchySkippingIntermediateFolders() {
        let paths = [
            "/Users/demo/work",
            "/Users/demo/work/기획",
            "/Users/demo/work/기획/주간리포트",
            "/Users/demo/work/프로젝트",
            "/Users/demo/Google Drive",
            "/Users/demo/Google Drive/Shared drives/팀공유",
            "/Users/demo/Google Drive/Shared drives/00_공유폴더",
        ]
        let nodes = BookmarkTree.build(paths: paths, autoNest: true, collapsed: [])
        #expect(nodes.map(\.path) == paths)
        #expect(nodes.map(\.depth) == [0, 1, 2, 1, 0, 1, 1])
        #expect(nodes[0].hasChildren && nodes[0].parentPath == nil)
        #expect(nodes[1].hasChildren && nodes[1].parentPath == "/Users/demo/work")
        #expect(nodes[2].depth == 2 && nodes[2].parentPath == "/Users/demo/work/기획")
        #expect(nodes[5].parentPath == "/Users/demo/Google Drive")
        #expect(nodes[6].parentPath == "/Users/demo/Google Drive")
        #expect(nodes.map(\.sectionIndex) == Array(0..<paths.count))
    }

    @Test func respectsPathBoundariesAndRootAncestor() {
        let paths = ["/work", "/workspace", "/work/sub"]
        let nodes = BookmarkTree.build(paths: paths, autoNest: true, collapsed: [])
        #expect(nodes.first(where: { $0.path == "/workspace" })?.depth == 0)
        #expect(nodes.first(where: { $0.path == "/workspace" })?.parentPath == nil)
        #expect(nodes.first(where: { $0.path == "/work/sub" })?.depth == 1)
        #expect(nodes.first(where: { $0.path == "/work/sub" })?.parentPath == "/work")

        #expect(BookmarkTree.isStrictAncestor("/", of: "/Users"))
        #expect(!BookmarkTree.isStrictAncestor("/", of: "/"))
        #expect(!BookmarkTree.isStrictAncestor("/work", of: "/workspace"))
        let rootNodes = BookmarkTree.build(paths: ["/", "/Users", "/Users/demo"], autoNest: true, collapsed: [])
        #expect(rootNodes.map(\.depth) == [0, 1, 2])
    }

    @Test func matchesNFCAndNFDAncestorsAndCollapsedState() {
        let nfdParent = "/Users/demo/프로젝트"
        let nfcChild = "/Users/demo/프로젝트/하위"
        let nfdCollapsedKey = nfdParent.decomposedStringWithCanonicalMapping

        let expanded = BookmarkTree.build(paths: [nfdParent, nfcChild], autoNest: true, collapsed: [])
        #expect(expanded.count == 2)
        #expect(expanded[0].hasChildren && !expanded[0].isCollapsed)
        #expect(expanded[1].depth == 1)

        let collapsed = BookmarkTree.build(paths: [nfdParent, nfcChild], autoNest: true, collapsed: [nfdCollapsedKey])
        #expect(collapsed.count == 1)
        #expect(collapsed[0].hasChildren && collapsed[0].isCollapsed)
    }

    @Test func autoNestFalseReturnsFlatListAndLegacyJSONDefaultsTrue() throws {
        let paths = ["/a", "/a/b", "/a/b/c"]
        let flat = BookmarkTree.build(paths: paths, autoNest: false, collapsed: ["/a"])
        #expect(flat.allSatisfy { $0.depth == 0 && $0.parentPath == nil && !$0.hasChildren && !$0.isCollapsed })
        #expect(flat.map(\.sectionIndex) == [0, 1, 2])

        let controller = SessionController(homePath: "/tmp/home")
        #expect(controller.autoNestBookmarksEnabled == true)
        let encoded = try JSONEncoder().encode(controller.snapshot.workspaces[0])
        var dict = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        dict.removeValue(forKey: "autoNestBookmarks")
        dict.removeValue(forKey: "collapsedBookmarkPaths")
        let legacy = try JSONDecoder().decode(WorkspaceState.self, from: JSONSerialization.data(withJSONObject: dict))
        #expect(legacy.autoNestBookmarks == nil)
        #expect(legacy.collapsedBookmarkPaths == nil)

        controller.toggleAutoNestBookmarks()
        #expect(controller.autoNestBookmarksEnabled == false)
        controller.toggleBookmarkCollapsed("/tmp/프로젝트")
        #expect(controller.isBookmarkCollapsed("/tmp/프로젝트"))
        controller.toggleBookmarkCollapsed("/tmp/프로젝트")
        #expect(controller.activeWorkspace.collapsedBookmarkPaths == nil)
    }
}
