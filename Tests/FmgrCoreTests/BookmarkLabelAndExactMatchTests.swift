import Foundation
import Testing
@testable import FmgrCore

@Suite("Bookmark labels and --ws-exact guard")
struct BookmarkLabelAndExactMatchTests {
    private func makeWorkspace(name: String, badge: String? = nil) -> WorkspaceState {
        WorkspaceState(
            name: name,
            badge: badge,
            leftPane: PaneState(tabs: [TabState(path: "/tmp")]),
            rightPane: PaneState(tabs: [TabState(path: "/tmp")])
        )
    }

    @Test("findWorkspaceIndex exact mode rejects substring collisions and matches index, badge, or case-insensitive name")
    func exactWorkspaceMatching() {
        let workspaces = [
            makeWorkspace(name: "Engineering", badge: "🛠️"),
            makeWorkspace(name: "Eng", badge: "⚡"),
        ]
        #expect(FmgrCLIRunner.findWorkspaceIndex(query: "engineer", in: workspaces, exact: false) == 0)
        #expect(FmgrCLIRunner.findWorkspaceIndex(query: "engineer", in: workspaces, exact: true) == nil)
        #expect(FmgrCLIRunner.findWorkspaceIndex(query: "eng", in: workspaces, exact: true) == 1)
        #expect(FmgrCLIRunner.findWorkspaceIndex(query: "2", in: workspaces, exact: true) == 1)
        #expect(FmgrCLIRunner.findWorkspaceIndex(query: "⚡", in: workspaces, exact: true) == 1)
        #expect(FmgrCLIRunner.findWorkspaceIndex(query: "ENGINEERING", in: workspaces, exact: true) == 0)
    }

    @Test("CLI validates --ws-exact and --label flag combinations")
    func cliFlagParsing() throws {
        #expect(throws: FmgrCLIError.self) {
            _ = try FmgrCLICommand.parse(arguments: ["bm", "list", "--ws-exact"])
        }
        #expect(throws: FmgrCLIError.self) {
            _ = try FmgrCLICommand.parse(arguments: ["bm", "list", "--label", "Short"])
        }
        #expect(throws: FmgrCLIError.self) {
            _ = try FmgrCLICommand.parse(arguments: ["bm", "rm", "--label", "Short", "/tmp/a"])
        }
        let addCmd = try FmgrCLICommand.parse(arguments: ["bm", "add", "--ws", "Eng", "--ws-exact", "--label", "API Docs", "/tmp/docs"])
        #expect(addCmd == .bookmarkAdd(path: "/tmp/docs", workspace: "Eng", section: nil, mark: nil, color: nil, resetColor: false, workspaceExact: true, label: "API Docs", clearLabel: false))

        let clearCmd = try FmgrCLICommand.parse(arguments: ["bm", "add", "--label", "clear", "/tmp/docs"])
        #expect(clearCmd == .bookmarkAdd(path: "/tmp/docs", workspace: nil, section: nil, mark: nil, color: nil, resetColor: false, workspaceExact: false, label: nil, clearLabel: true))
    }

    @Test("setBookmarkLabel updates, clears, rejects unbookmarked paths, and cleans up on removal")
    func bookmarkLabelLifecycle() {
        var ws = makeWorkspace(name: "Main")
        let path = "/tmp/very-long-project-folder-name"
        let r0 = ws.setBookmarkLabel("Short", for: path)
        #expect(!r0)
        #expect(ws.bookmarkDisplayTitle(for: path) == "very-long-project-folder-name")

        _ = ws.addBookmark(path)
        let r1 = ws.setBookmarkLabel("  API  ", for: path)
        #expect(r1)
        #expect(ws.bookmarkLabel(for: path) == "API")
        #expect(ws.bookmarkDisplayTitle(for: path) == "API")
        let r2 = ws.setBookmarkLabel("API", for: path)
        #expect(!r2)

        let r3 = ws.setBookmarkLabel("   ", for: path)
        #expect(r3)
        #expect(ws.bookmarkLabels == nil)
        #expect(ws.bookmarkDisplayTitle(for: path) == "very-long-project-folder-name")

        _ = ws.setBookmarkLabel("API", for: path)
        _ = ws.removeBookmark(path)
        #expect(ws.bookmarkLabels == nil)

        // Auto-added marked bookmark clears its label when mark is removed.
        let markedPath = "/tmp/auto-marked-folder"
        _ = ws.addBookmark(markedPath, mark: "active")
        let r4 = ws.setBookmarkLabel("Auto", for: markedPath)
        #expect(r4)
        let r5 = ws.removeBookmark(markedPath, withMark: "active")
        #expect(r5)
        #expect(ws.bookmarkLabels == nil)
    }

    @Test("SessionSnapshot and RemoteCommand preserve bookmarkLabels and label fields with legacy decode")
    func codableRoundTripAndLegacyDecode() throws {
        var snap = SessionController.defaultSnapshot(homePath: "/tmp")
        _ = snap.workspaces[0].addBookmark("/tmp/deep-folder")
        _ = snap.workspaces[0].setBookmarkLabel("Deep", for: "/tmp/deep-folder")
        let data = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: data)
        #expect(decoded.workspaces[0].bookmarkLabel(for: "/tmp/deep-folder") == "Deep")

        var dict = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        var wsList = dict["workspaces"] as! [[String: Any]]
        wsList[0].removeValue(forKey: "bookmarkLabels")
        dict["workspaces"] = wsList
        let legacyDecoded = try JSONDecoder().decode(SessionSnapshot.self, from: try JSONSerialization.data(withJSONObject: dict))
        #expect(legacyDecoded.workspaces[0].bookmarkLabels == nil)

        let cmd = RemoteCommand(action: .addWorkspaceBookmark, path: "/tmp/deep-folder", label: "Deep", clearLabel: false)
        let decodedCmd = try JSONDecoder().decode(RemoteCommand.self, from: try JSONEncoder().encode(cmd))
        #expect(decodedCmd.label == "Deep")
        #expect(decodedCmd.clearLabel == false)
    }
}
