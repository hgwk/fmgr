import Foundation
import Testing
@testable import FmgrCore

/// `fmgr bm list|add|rm --ws <target>`: another workspace's bookmarks, never switching to it.
struct FmgrCLIWorkspaceBookmarkTests {
    /// "Main" (active, bookmark alpha) and "💼 Works" (bookmark beta) in a temp store; gamma is not bookmarked.
    struct Fixture {
        let root: URL
        let storeURL: URL
        let store: SessionStore
        let alpha: String, beta: String, gamma: String
        let mainID: UUID, worksID: UUID

        init() throws {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-ws-bm-\(UUID().uuidString)")
            root = base
            let dirs = ["alpha", "beta", "gamma"].map { base.appendingPathComponent($0) }
            for dir in dirs { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
            (alpha, beta, gamma) = (DirectoryHistory.normalize(dirs[0].path), DirectoryHistory.normalize(dirs[1].path), DirectoryHistory.normalize(dirs[2].path))
            storeURL = root.appendingPathComponent("session.json")
            store = SessionStore(fileURL: storeURL)
            let main = WorkspaceState(name: "Main", leftPane: PaneState(tabs: [TabState(path: alpha)]), rightPane: PaneState(tabs: [TabState(path: alpha)]), pinnedFolders: [alpha])
            let works = WorkspaceState(name: "Works", badge: "💼", leftPane: PaneState(tabs: [TabState(path: beta)]), rightPane: PaneState(tabs: [TabState(path: beta)]), pinnedFolders: [beta])
            (mainID, worksID) = (main.id, works.id)
            try store.save(SessionSnapshot(workspaces: [main, works], activeWorkspaceID: main.id, visitHistory: VisitHistory()))
        }

        func cleanup() { try? FileManager.default.removeItem(at: root) }

        func snapshot() throws -> SessionSnapshot { try #require(store.load()) }

        func env(guiRunning: Bool, sent: Sent = Sent()) -> FmgrCLIEnvironment {
            FmgrCLIEnvironment(store: store, currentDirectory: root.path, isGUIRunning: { guiRunning }, sendRemote: { sent.commands.append($0); return true })
        }
    }

    final class Sent: @unchecked Sendable { var commands: [RemoteCommand] = [] }

    @Test func parsesWorkspaceOptionAnywhereInBookmarkCommands() throws {
        let parse = { (args: [String]) in try FmgrCLICommand.parse(arguments: args, currentDirectory: "/tmp/x") }
        #expect(try parse(["bm"]) == .bookmarksList(json: false, workspace: nil))
        #expect(try parse(["bm", "--ws", "2"]) == .bookmarksList(json: false, workspace: "2"))
        #expect(try parse(["bm", "--ws", "2", "--json"]) == .bookmarksList(json: true, workspace: "2"))
        #expect(try parse(["bm", "--json", "--ws", "💼"]) == .bookmarksList(json: true, workspace: "💼"))
        #expect(try parse(["bookmarks", "list", "--ws", "Works", "--json"]) == .bookmarksList(json: true, workspace: "Works"))
        #expect(try parse(["bm", "add", "--ws", "2", "/tmp/a"]) == .bookmarkAdd(path: "/tmp/a", workspace: "2"))
        #expect(try parse(["bm", "add", "/tmp/a", "--ws", "2"]) == .bookmarkAdd(path: "/tmp/a", workspace: "2"))
        #expect(try parse(["bm", "add", "--ws", "2"]) == .bookmarkAdd(path: "/tmp/x", workspace: "2"))
        #expect(try parse(["bm", "rm", "--ws", "Lab", "sub"]) == .bookmarkRemove(path: "/tmp/x/sub", workspace: "Lab"))
        for bad in [["bm", "--ws"], ["bm", "--ws", "--json"], ["bm", "--ws", " "], ["bm", "--ws", "1", "--ws", "2"], ["bm", "add", "--ws"]] {
            #expect(throws: FmgrCLIError.self) { _ = try parse(bad) }
        }
    }

    @Test func listsAnotherWorkspaceByIndexNameOrBadgeWithoutSwitching() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)
        for target in ["2", "works", "💼"] {
            let listed = FmgrCLIRunner.run(arguments: ["bm", "list", "--ws", target, "--json"], env: env)
            #expect(listed.exitCode == 0)
            #expect(try JSONDecoder().decode([String].self, from: Data(listed.stdout.utf8)) == [f.beta])
        }
        #expect(FmgrCLIRunner.run(arguments: ["bm", "--ws", "1"], env: env).stdout == f.alpha + "\n")
        #expect(FmgrCLIRunner.run(arguments: ["bm"], env: env).stdout == f.alpha + "\n")
        for target in ["Nope", "3"] {
            let missing = FmgrCLIRunner.run(arguments: ["bm", "--ws", target], env: env)
            #expect(missing.exitCode == 1)
            #expect(missing.stdout.isEmpty)
            #expect(missing.stderr == "fmgr: No workspace matches '\(target)' (see fmgr ws list)\n")
        }
        #expect(try f.snapshot().activeWorkspaceID == f.mainID)
    }

    @Test func addsOnlyToTheTargetWorkspaceAndIsIdempotentWhenGUIIsNotRunning() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)
        let file = f.gamma + "/note.txt"
        try Data("x".utf8).write(to: URL(fileURLWithPath: file))

        let added = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", f.gamma], env: env)
        #expect(added == FmgrCLIResult(exitCode: 0, stdout: "Bookmarked \(f.gamma) in 💼 Works\n"))
        let again = FmgrCLIRunner.run(arguments: ["bm", "add", file, "--ws", "💼"], env: env)
        #expect(again == FmgrCLIResult(exitCode: 0, stdout: "Already bookmarked in 💼 Works: \(f.gamma)\n"))

        let before = try Data(contentsOf: f.storeURL)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "9", f.gamma], env: env).exitCode == 1)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "2", f.root.path + "/missing"], env: env).exitCode == 1)
        #expect(try Data(contentsOf: f.storeURL) == before)

        let snap = try f.snapshot()
        #expect(snap.activeWorkspaceID == f.mainID)
        #expect(snap.workspaces[0].pinnedFolders == [f.alpha])
        #expect(snap.workspaces[1].pinnedFolders == [f.beta, f.gamma])
    }

    @Test func removesOnlyFromTheTargetWorkspaceWhenGUIIsNotRunning() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "2", f.alpha], env: env).exitCode == 0)

        let removed = FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "2", f.alpha], env: env)
        #expect(removed == FmgrCLIResult(exitCode: 0, stdout: "Removed bookmark \(f.alpha) from 💼 Works\n"))
        let absent = FmgrCLIRunner.run(arguments: ["bm", "rm", f.alpha, "--ws", "Works"], env: env)
        #expect(absent == FmgrCLIResult(exitCode: 0, stdout: "Not bookmarked in 💼 Works: \(f.alpha)\n"))

        let snap = try f.snapshot()
        #expect(snap.activeWorkspaceID == f.mainID)
        #expect(snap.workspaces[0].pinnedFolders == [f.alpha])
        #expect(snap.workspaces[1].pinnedFolders == [f.beta])
    }

    @Test func routesTargetedMutationsToTheRunningGUIWithoutWritingTheStore() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let sent = Sent()
        let env = f.env(guiRunning: true, sent: sent)
        let before = try Data(contentsOf: f.storeURL)

        let added = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "2", f.gamma], env: env)
        #expect(added == FmgrCLIResult(exitCode: 0, stdout: "Sent addWorkspaceBookmark: \(f.gamma)\n"))
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "💼", f.beta], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Nope", f.gamma], env: env).exitCode == 1)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", f.gamma], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "--ws", "2"], env: env).stdout == f.beta + "\n")

        #expect(sent.commands == [
            RemoteCommand(action: .addWorkspaceBookmark, path: f.gamma, workspaceQuery: f.worksID.uuidString, name: "💼 Works"),
            RemoteCommand(action: .removeWorkspaceBookmark, path: f.beta, workspaceQuery: f.worksID.uuidString, name: "💼 Works"),
            RemoteCommand(action: .addBookmark, path: f.gamma),
            RemoteCommand(action: .activityPing, summary: "bm list --ws 2"),
        ])
        #expect(sent.commands[0].descriptionSummary == "bm add gamma → 💼 Works")
        #expect(sent.commands[1].descriptionSummary == "bm rm beta → 💼 Works")
        #expect(try Data(contentsOf: f.storeURL) == before)
    }

    @MainActor @Test func sessionChangesAnotherWorkspaceBookmarksWithoutSwitching() {
        let main = WorkspaceState(name: "Main", leftPane: PaneState(tabs: [TabState(path: "/a")]), rightPane: PaneState(tabs: [TabState(path: "/a")]), pinnedFolders: ["/a"])
        let works = WorkspaceState(name: "Works", badge: "💼", leftPane: PaneState(tabs: [TabState(path: "/b")]), rightPane: PaneState(tabs: [TabState(path: "/b")]), pinnedFolders: ["/b"], bookmarkSectionOrder: ["Projects"], bookmarkSectionByPath: ["/b": "Projects"])
        let session = SessionController(snapshot: SessionSnapshot(workspaces: [main, works], activeWorkspaceID: main.id, visitHistory: VisitHistory()))
        var changes = 0
        session.onChange = { changes += 1 }

        #expect(session.workspaceID(forTarget: works.id.uuidString) == works.id)
        #expect(session.workspaceID(forTarget: "2") == works.id)
        #expect(session.workspaceID(forTarget: "💼") == works.id)
        #expect(session.workspaceID(forTarget: "Nope") == nil)
        #expect(session.workspaceID(forTarget: nil) == nil)

        #expect(session.addBookmark("/c/", toWorkspace: works.id))
        #expect(!session.addBookmark("/c", toWorkspace: works.id))
        #expect(session.removeBookmark("/b", fromWorkspace: works.id))
        #expect(!session.removeBookmark("/b", fromWorkspace: works.id))
        #expect(!session.addBookmark("/d", toWorkspace: UUID()))

        #expect(session.snapshot.activeWorkspaceID == main.id)
        #expect(session.snapshot.workspaces[0].pinnedFolders == ["/a"])
        #expect(session.snapshot.workspaces[1].pinnedFolders == ["/c"])
        #expect(session.snapshot.workspaces[1].bookmarkSectionByPath == nil)
        #expect(changes == 2)
    }
}
