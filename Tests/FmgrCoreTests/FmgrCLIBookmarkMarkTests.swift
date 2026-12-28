import Foundation
import Testing
@testable import FmgrCore

/// `fmgr bm list|add|rm --mark <tag> [--ws <target>]`: single-list status indicator dots.
struct FmgrCLIBookmarkMarkTests {
    struct Fixture {
        let root: URL
        let storeURL: URL
        let store: SessionStore
        let manualPath: String
        let autoPath: String
        let otherPath: String
        let mainID: UUID
        let worksID: UUID

        init() throws {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-bm-mark-\(UUID().uuidString)")
            root = base
            let dirs = ["manual", "auto", "other"].map { base.appendingPathComponent($0) }
            for dir in dirs { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
            manualPath = DirectoryHistory.normalize(dirs[0].path)
            autoPath = DirectoryHistory.normalize(dirs[1].path)
            otherPath = DirectoryHistory.normalize(dirs[2].path)
            storeURL = root.appendingPathComponent("session.json")
            store = SessionStore(fileURL: storeURL)
            let main = WorkspaceState(
                name: "Main",
                leftPane: PaneState(tabs: [TabState(path: otherPath)]),
                rightPane: PaneState(tabs: [TabState(path: otherPath)]),
                pinnedFolders: [otherPath]
            )
            let works = WorkspaceState(
                name: "Works",
                badge: "💼",
                leftPane: PaneState(tabs: [TabState(path: manualPath)]),
                rightPane: PaneState(tabs: [TabState(path: manualPath)]),
                pinnedFolders: [manualPath]
            )
            (mainID, worksID) = (main.id, works.id)
            try store.save(SessionSnapshot(workspaces: [main, works], activeWorkspaceID: main.id, visitHistory: VisitHistory()))
        }

        func cleanup() { try? FileManager.default.removeItem(at: root) }
        func snapshot() throws -> SessionSnapshot { try #require(store.load()) }
        func env(guiRunning: Bool, sent: Sent = Sent()) -> FmgrCLIEnvironment {
            FmgrCLIEnvironment(
                store: store,
                currentDirectory: root.path,
                isGUIRunning: { guiRunning },
                sendRemote: { sent.commands.append($0); return true }
            )
        }
    }

    final class Sent: @unchecked Sendable { var commands: [RemoteCommand] = [] }

    @Test func parsesMarkOptionAnywhereAndRejectsInvalidCombinations() throws {
        let parse = { (args: [String]) in try FmgrCLICommand.parse(arguments: args, currentDirectory: "/tmp/x") }
        #expect(try parse(["bm", "--mark", "Active"]) == .bookmarksList(json: false, workspace: nil, section: nil, mark: "active"))
        #expect(try parse(["bm", "list", "--ws", "Works", "--mark", "HOLD", "--json"]) == .bookmarksList(json: true, workspace: "Works", section: nil, mark: "hold"))
        #expect(try parse(["bm", "add", "--mark", "active", "--ws", "2", "/tmp/a"]) == .bookmarkAdd(path: "/tmp/a", workspace: "2", section: nil, mark: "active"))
        #expect(try parse(["bm", "add", "/tmp/a", "--mark", "active"]) == .bookmarkAdd(path: "/tmp/a", workspace: nil, section: nil, mark: "active"))
        #expect(try parse(["bm", "rm", "--ws", "Works", "/tmp/a", "--mark", "done"]) == .bookmarkRemove(path: "/tmp/a", workspace: "Works", section: nil, mark: "done"))
        for bad in [
            ["bm", "--mark"],
            ["bm", "--mark", "--json"],
            ["bm", "--mark", "  "],
            ["bm", "--mark", "a", "--mark", "b"],
            ["bm", "--mark", "active", "--section", "Active"],
        ] {
            #expect(throws: FmgrCLIError.self) { _ = try parse(bad) }
        }
    }

    @Test func listsMarksPreservingOrderAndReturnsEmptyWhenNone() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)
        let empty = FmgrCLIRunner.run(arguments: ["bm", "list", "--ws", "Works", "--mark", "active", "--json"], env: env)
        #expect(empty.exitCode == 0)
        #expect(try JSONDecoder().decode([String].self, from: Data(empty.stdout.utf8)) == [])

        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "Active", f.manualPath], env: env)
        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "active", f.autoPath], env: env)
        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "hold", f.otherPath], env: env)

        let listed = FmgrCLIRunner.run(arguments: ["bm", "list", "--ws", "Works", "--mark", "ACTIVE", "--json"], env: env)
        #expect(try JSONDecoder().decode([String].self, from: Data(listed.stdout.utf8)) == [f.manualPath, f.autoPath])
        #expect(try f.snapshot().activeWorkspaceID == f.mainID)
    }

    @Test func addPreservesManualOwnershipAndIsIdempotent() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)

        // Manual bookmark gets autoAdded == false, no duplicate.
        let r1 = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "active", f.manualPath], env: env)
        #expect(r1.exitCode == 0)
        let r2 = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "ACTIVE", f.manualPath], env: env)
        #expect(r2.stdout.contains("Already marked"))

        // New folder gets autoAdded == true.
        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "active", f.autoPath], env: env)

        // Retagging preserves existing autoAdded flag.
        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "hold", f.manualPath], env: env)

        let works = try f.snapshot().workspaces[1]
        #expect(works.pinnedFolders == [f.manualPath, f.autoPath])
        #expect(works.bookmarkMark(for: f.manualPath) == BookmarkMark(tag: "hold", autoAdded: false))
        #expect(works.bookmarkMark(for: f.autoPath) == BookmarkMark(tag: "active", autoAdded: true))
    }

    @Test func removeDeletesAutoAddedButKeepsManualBookmarksAndIgnoresOtherTags() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)
        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "active", f.manualPath], env: env)
        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "active", f.autoPath], env: env)

        // Wrong tag is a safe no-op.
        let wrongTag = FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--mark", "hold", f.autoPath], env: env)
        #expect(wrongTag.exitCode == 0)
        #expect(wrongTag.stdout.contains("Not marked"))

        // Removing active from manual bookmark strips only the mark.
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--mark", "active", f.manualPath], env: env).exitCode == 0)
        // Removing active from auto-added bookmark deletes the bookmark too.
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--mark", "active", f.autoPath], env: env).exitCode == 0)

        let works = try f.snapshot().workspaces[1]
        #expect(works.pinnedFolders == [f.manualPath])
        #expect(works.bookmarkMarks == nil)

        // Unmarked manual bookmark is untouched by rm --mark.
        let noop = FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--mark", "active", f.manualPath], env: env)
        #expect(noop.stdout.contains("Not marked"))
        #expect(try f.snapshot().workspaces[1].pinnedFolders == [f.manualPath])
    }

    @Test func manualRemoveClearsStaleMarkAndLegacyJSONDecodesCleanly() throws {
        var ws = WorkspaceState(
            name: "Works",
            leftPane: PaneState(tabs: [TabState(path: "/a")]),
            rightPane: PaneState(tabs: [TabState(path: "/a")]),
            pinnedFolders: ["/a"]
        )
        let marked = ws.addBookmark("/a", mark: "active")
        #expect(marked)
        #expect(ws.bookmarkMark(for: "/a") == BookmarkMark(tag: "active", autoAdded: false))
        let removed = ws.removeBookmark("/a")
        #expect(removed)
        #expect(ws.bookmarkMarks == nil)

        let cmd = RemoteCommand(action: .addWorkspaceBookmark, path: "/tmp/a", workspaceQuery: "id-1", name: "💼 Works", mark: "active")
        let decoded = try JSONDecoder().decode(RemoteCommand.self, from: try JSONEncoder().encode(cmd))
        #expect(decoded == cmd)
        #expect(decoded.descriptionSummary == "bm add a → 💼 Works •active")

        let legacy = try JSONDecoder().decode(RemoteCommand.self, from: Data(#"{"action":"addBookmark","path":"/tmp/a","newTab":false,"split":false}"#.utf8))
        #expect(legacy.mark == nil)
        #expect(legacy.descriptionSummary == "bm add a")
    }

    @Test func routesMarkMutationsToRunningGUIWithoutWritingStore() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let sent = Sent()
        let env = f.env(guiRunning: true, sent: sent)
        let before = try Data(contentsOf: f.storeURL)

        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--mark", "Active", f.autoPath], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--mark", "active", f.autoPath], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--mark", "hold", f.otherPath], env: env).exitCode == 0)
        #expect(sent.commands == [
            RemoteCommand(action: .addWorkspaceBookmark, path: f.autoPath, workspaceQuery: f.worksID.uuidString, name: "💼 Works", mark: "active"),
            RemoteCommand(action: .removeWorkspaceBookmark, path: f.autoPath, workspaceQuery: f.worksID.uuidString, name: "💼 Works", mark: "active"),
            RemoteCommand(action: .addBookmark, path: f.otherPath, mark: "hold"),
        ])
        #expect(try Data(contentsOf: f.storeURL) == before)
    }
}
