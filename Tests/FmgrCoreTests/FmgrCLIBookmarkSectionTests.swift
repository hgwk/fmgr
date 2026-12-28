import Foundation
import Testing
@testable import FmgrCore

/// `fmgr bm list|add|rm --section <name> [--ws <target>]`: scopes bookmark syncs to one named section.
struct FmgrCLIBookmarkSectionTests {
    struct Fixture {
        let root: URL
        let storeURL: URL
        let store: SessionStore
        let alpha: String, beta: String, gamma: String, delta: String
        let mainID: UUID, worksID: UUID

        init() throws {
            let base = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-bm-sec-\(UUID().uuidString)")
            root = base
            let dirs = ["alpha", "beta", "gamma", "delta"].map { base.appendingPathComponent($0) }
            for dir in dirs { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
            alpha = DirectoryHistory.normalize(dirs[0].path)
            beta = DirectoryHistory.normalize(dirs[1].path)
            gamma = DirectoryHistory.normalize(dirs[2].path)
            delta = DirectoryHistory.normalize(dirs[3].path)
            storeURL = root.appendingPathComponent("session.json")
            store = SessionStore(fileURL: storeURL)
            let main = WorkspaceState(
                name: "Main",
                leftPane: PaneState(tabs: [TabState(path: alpha)]),
                rightPane: PaneState(tabs: [TabState(path: alpha)]),
                pinnedFolders: [alpha]
            )
            let works = WorkspaceState(
                name: "Works",
                badge: "💼",
                leftPane: PaneState(tabs: [TabState(path: beta)]),
                rightPane: PaneState(tabs: [TabState(path: beta)]),
                pinnedFolders: [beta, gamma],
                bookmarkSectionOrder: ["Manual"],
                bookmarkSectionByPath: [beta: "Manual"]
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

    @Test func parsesSectionOptionAnywhereAndRejectsInvalidValues() throws {
        let parse = { (args: [String]) in try FmgrCLICommand.parse(arguments: args, currentDirectory: "/tmp/x") }
        #expect(try parse(["bm", "--section", "Active"]) == .bookmarksList(json: false, workspace: nil, section: "Active"))
        #expect(try parse(["bm", "list", "--ws", "Works", "--section", "Active", "--json"]) == .bookmarksList(json: true, workspace: "Works", section: "Active"))
        #expect(try parse(["bm", "add", "--section", "Active", "--ws", "2", "/tmp/a"]) == .bookmarkAdd(path: "/tmp/a", workspace: "2", section: "Active"))
        #expect(try parse(["bm", "add", "/tmp/a", "--section", "Active"]) == .bookmarkAdd(path: "/tmp/a", workspace: nil, section: "Active"))
        #expect(try parse(["bm", "rm", "--ws", "Works", "/tmp/a", "--section", "Active"]) == .bookmarkRemove(path: "/tmp/a", workspace: "Works", section: "Active"))
        for bad in [
            ["bm", "--section"],
            ["bm", "--section", "--json"],
            ["bm", "--section", "  "],
            ["bm", "--section", "A", "--section", "B"],
            ["bm", "add", "--section"],
        ] {
            #expect(throws: FmgrCLIError.self) { _ = try parse(bad) }
        }
    }

    @Test func listsOnlyMatchingSectionCaseInsensitivelyAndReturnsEmptyWhenAbsent() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)

        let missing = FmgrCLIRunner.run(arguments: ["bm", "list", "--ws", "Works", "--section", "Active", "--json"], env: env)
        #expect(missing.exitCode == 0)
        #expect(try JSONDecoder().decode([String].self, from: Data(missing.stdout.utf8)) == [])
        #expect(FmgrCLIRunner.run(arguments: ["bm", "--ws", "Works", "--section", "Active"], env: env).stdout.isEmpty)

        let manual = FmgrCLIRunner.run(arguments: ["bm", "list", "--ws", "Works", "--section", "manual", "--json"], env: env)
        #expect(manual.exitCode == 0)
        #expect(try JSONDecoder().decode([String].self, from: Data(manual.stdout.utf8)) == [f.beta])
        #expect(try f.snapshot().activeWorkspaceID == f.mainID)
    }

    @Test func addCreatesSectionIsIdempotentMovesUngroupedAndPreservesManualBookmarks() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)

        let added = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--section", "Active", f.delta], env: env)
        #expect(added.exitCode == 0)
        let repeated = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--section", "active", f.delta], env: env)
        #expect(repeated.exitCode == 0)
        #expect(repeated.stdout.contains("Already in section"))

        // Moving ungrouped gamma into Active must not duplicate gamma.
        let moved = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--section", "Active", f.gamma], env: env)
        #expect(moved.exitCode == 0)

        let snap = try f.snapshot()
        #expect(snap.activeWorkspaceID == f.mainID)
        let works = snap.workspaces[1]
        #expect(works.bookmarkSectionOrder == ["Manual", "Active"])
        #expect(works.bookmarks(inSection: "Manual") == [f.beta])
        #expect(works.bookmarks(inSection: "Active") == [f.gamma, f.delta])
        #expect(works.pinnedFolders == [f.beta, f.gamma, f.delta])
    }

    @Test func removeDeletesOnlyWhenBookmarkBelongsToSpecifiedSection() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let env = f.env(guiRunning: false)
        _ = FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--section", "Active", f.delta], env: env)

        // Cannot delete Manual (beta) or ungrouped (gamma) via Active.
        let wrongSec = FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--section", "Active", f.beta], env: env)
        #expect(wrongSec.exitCode == 0)
        #expect(wrongSec.stdout.contains("Not in section"))
        let ungrouped = FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--section", "Active", f.gamma], env: env)
        #expect(ungrouped.exitCode == 0)
        #expect(ungrouped.stdout.contains("Not in section"))

        // Deleting delta from Active succeeds and preserves beta, gamma, and active workspace.
        let ok = FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--section", "Active", f.delta], env: env)
        #expect(ok.exitCode == 0)
        #expect(ok.stdout.contains("Removed bookmark"))

        let snap = try f.snapshot()
        #expect(snap.activeWorkspaceID == f.mainID)
        #expect(snap.workspaces[1].bookmarks(inSection: "Manual") == [f.beta])
        #expect(snap.workspaces[1].bookmarks(inSection: "Active") == [])
        #expect(snap.workspaces[1].pinnedFolders == [f.beta, f.gamma])
    }

    @Test func remoteCommandEncodesSectionAndDecodesLegacyPayload() throws {
        let cmd = RemoteCommand(action: .addWorkspaceBookmark, path: "/tmp/delta", workspaceQuery: "id-1", name: "💼 Works", section: "Active")
        let encoded = try JSONEncoder().encode(cmd)
        let decoded = try JSONDecoder().decode(RemoteCommand.self, from: encoded)
        #expect(decoded == cmd)
        #expect(decoded.descriptionSummary == "bm add delta → 💼 Works [Active]")

        let legacyJSON = #"{"action":"addBookmark","path":"/tmp/alpha","newTab":false,"split":false}"#
        let legacy = try JSONDecoder().decode(RemoteCommand.self, from: Data(legacyJSON.utf8))
        #expect(legacy.section == nil)
        #expect(legacy.descriptionSummary == "bm add alpha")
    }

    @Test func routesSectionMutationsToRunningGUIWithoutMutatingStore() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let sent = Sent()
        let env = f.env(guiRunning: true, sent: sent)
        let before = try Data(contentsOf: f.storeURL)

        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--ws", "Works", "--section", "Active", f.delta], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", "--ws", "Works", "--section", "Active", f.delta], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--section", "Active", f.alpha], env: env).exitCode == 0)
        #expect(sent.commands == [
            RemoteCommand(action: .addWorkspaceBookmark, path: f.delta, workspaceQuery: f.worksID.uuidString, name: "💼 Works", section: "Active"),
            RemoteCommand(action: .removeWorkspaceBookmark, path: f.delta, workspaceQuery: f.worksID.uuidString, name: "💼 Works", section: "Active"),
            RemoteCommand(action: .addBookmark, path: f.alpha, section: "Active"),
        ])
        #expect(try Data(contentsOf: f.storeURL) == before)
    }
}
