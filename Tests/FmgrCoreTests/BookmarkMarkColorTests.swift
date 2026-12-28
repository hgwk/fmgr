import Foundation
import Testing
@testable import FmgrCore

@Suite("BookmarkMarkColor")
struct BookmarkMarkColorTests {
    @Test func normalizesPresetsAliasesHexAndRejectsInvalid() {
        #expect(BookmarkMarkColor.normalize("cobalt") == "cobalt")
        #expect(BookmarkMarkColor.normalize("BLUE") == "cobalt")
        #expect(BookmarkMarkColor.normalize("amber") == "orange")
        #expect(BookmarkMarkColor.normalize("violet") == "purple")
        #expect(BookmarkMarkColor.normalize("grey") == "gray")
        #expect(BookmarkMarkColor.normalize("#E04F5F") == "#e04f5f")
        #expect(BookmarkMarkColor.normalize("00AA88") == "#00aa88")
        #expect(BookmarkMarkColor.isResetKeyword("DEFAULT"))
        #expect(BookmarkMarkColor.isResetKeyword("clear"))
        #expect(BookmarkMarkColor.normalize("neon") == nil)
        #expect(BookmarkMarkColor.normalize("#12345") == nil)
        #expect(BookmarkMarkColor.normalize("#zzzzzz") == nil)
        #expect(BookmarkMarkColor.normalize("  ") == nil)
    }

    @Test func resolvesPrecedenceItemOverTagOverDefault() {
        let tagColors = ["active": "green", "custom": "purple"]
        #expect(BookmarkMarkColor.resolved(tag: "active", itemColor: "#e04f5f", tagColors: tagColors) == "#e04f5f")
        #expect(BookmarkMarkColor.resolved(tag: "active", itemColor: nil, tagColors: tagColors) == "green")
        #expect(BookmarkMarkColor.resolved(tag: "hold", itemColor: nil, tagColors: tagColors) == "orange")
        #expect(BookmarkMarkColor.resolved(tag: "done", itemColor: nil, tagColors: nil) == "green")
        #expect(BookmarkMarkColor.resolved(tag: "custom", itemColor: nil, tagColors: tagColors) == "purple")
        #expect(BookmarkMarkColor.resolved(tag: "other", itemColor: nil, tagColors: nil) == "gray")
    }

    @Test func addBookmarkSupportsColorOverrideResetAndTagChangeRules() {
        var ws = WorkspaceState(
            name: "Works",
            leftPane: PaneState(tabs: [TabState(path: "/m")]),
            rightPane: PaneState(tabs: [TabState(path: "/m")]),
            pinnedFolders: ["/m"]
        )
        let r1 = ws.addBookmark("/m", mark: "active", color: "purple")
        #expect(r1)
        #expect(ws.bookmarkMark(for: "/m") == BookmarkMark(tag: "active", autoAdded: false, color: "purple"))

        // Idempotent when same tag and color.
        let r2 = ws.addBookmark("/m", mark: "active", color: "violet")
        #expect(!r2)

        // Omitting color on same tag preserves existing override.
        let r3 = ws.addBookmark("/m", mark: "active")
        #expect(!r3)
        #expect(ws.bookmarkMark(for: "/m")?.color == "purple")

        // Changing tag without explicit color drops override so new tag's color applies.
        let r4 = ws.addBookmark("/m", mark: "hold")
        #expect(r4)
        #expect(ws.bookmarkMark(for: "/m") == BookmarkMark(tag: "hold", autoAdded: false, color: nil))

        // Explicit color and resetColor.
        let r5 = ws.addBookmark("/a", mark: "active", color: "#e04f5f")
        #expect(r5)
        #expect(ws.bookmarkMark(for: "/a") == BookmarkMark(tag: "active", autoAdded: true, color: "#e04f5f"))
        let r6 = ws.addBookmark("/a", mark: "active", resetColor: true)
        #expect(r6)
        #expect(ws.bookmarkMark(for: "/a") == BookmarkMark(tag: "active", autoAdded: true, color: nil))
        let r7 = ws.addBookmark("/a", mark: "active", resetColor: true)
        #expect(!r7)
    }

    @Test func decodesLegacySnapshotAndRoundTripsGlobalTagColors() throws {
        let ws = WorkspaceState(
            name: "Main",
            leftPane: PaneState(tabs: [TabState(path: "/a")]),
            rightPane: PaneState(tabs: [TabState(path: "/a")])
        )
        let snap = SessionSnapshot(
            workspaces: [ws],
            activeWorkspaceID: ws.id,
            visitHistory: VisitHistory(),
            bookmarkMarkColors: ["active": "green", "hold": "#e04f5f"]
        )
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: try JSONEncoder().encode(snap))
        #expect(decoded.bookmarkMarkColors == ["active": "green", "hold": "#e04f5f"])

        let legacyMark = try JSONDecoder().decode(BookmarkMark.self, from: Data(#"{"tag":"active","autoAdded":true}"#.utf8))
        #expect(legacyMark.color == nil)
    }

    @Test func parsesAndValidatesCLIColorOptionAndRemoteCommand() throws {
        let parse = { (args: [String]) in try FmgrCLICommand.parse(arguments: args, currentDirectory: "/tmp/x") }
        #expect(try parse(["bm", "add", "--mark", "active", "--color", "purple", "/tmp/a"]) == .bookmarkAdd(path: "/tmp/a", workspace: nil, section: nil, mark: "active", color: "purple", resetColor: false))
        #expect(try parse(["bm", "add", "--mark", "active", "--color", "#E04F5F", "/tmp/a"]) == .bookmarkAdd(path: "/tmp/a", workspace: nil, section: nil, mark: "active", color: "#e04f5f", resetColor: false))
        #expect(try parse(["bm", "add", "--mark", "active", "--color", "default", "/tmp/a"]) == .bookmarkAdd(path: "/tmp/a", workspace: nil, section: nil, mark: "active", color: nil, resetColor: true))

        for bad in [
            ["bm", "add", "--color", "green", "/tmp/a"],
            ["bm", "list", "--mark", "active", "--color", "green"],
            ["bm", "rm", "--mark", "active", "--color", "green", "/tmp/a"],
            ["bm", "add", "--mark", "active", "--color", "invalid", "/tmp/a"],
        ] {
            #expect(throws: FmgrCLIError.self) { _ = try parse(bad) }
        }

        let cmd = RemoteCommand(action: .addBookmark, path: "/tmp/a", mark: "active", color: "#e04f5f", clearColor: nil)
        let decoded = try JSONDecoder().decode(RemoteCommand.self, from: try JSONEncoder().encode(cmd))
        #expect(decoded == cmd)
    }
}
