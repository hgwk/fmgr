import Foundation
import Testing
@testable import FmgrCore

struct FmgrCLIFailureTests {
    private final class Box: @unchecked Sendable { var commands: [RemoteCommand] = [] }

    private func withRoot(_ body: (URL, SessionStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-fail-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root, SessionStore(fileURL: root.appendingPathComponent("session.json")))
    }

    private func workspace(_ name: String, badge: String? = nil) -> WorkspaceState {
        WorkspaceState(name: name, badge: badge, leftPane: PaneState(tabs: [TabState(path: "/tmp")]), rightPane: PaneState(tabs: [TabState(path: "/tmp")]), pinnedFolders: [])
    }

    private func save(_ workspaces: [WorkspaceState], to store: SessionStore) throws {
        try store.save(SessionSnapshot(workspaces: workspaces, activeWorkspaceID: workspaces[0].id, visitHistory: VisitHistory()))
    }

    private func environment(_ root: URL, _ store: SessionStore, running: Bool, box: Box = Box(), timeout: TimeInterval = 0) -> FmgrCLIEnvironment {
        FmgrCLIEnvironment(
            store: store, liveStateURL: root.appendingPathComponent("live-state.json"), homeDirectory: root,
            currentDirectory: root.path, isGUIRunning: { running },
            sendRemote: { box.commands.append($0); return true }, workspaceLookupTimeout: timeout
        )
    }

    private func error(in result: FmgrCLIResult) throws -> String? {
        (try JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])?["error"] as? String
    }

    @Test(arguments: [true, false])
    func unknownWorkspaceIsRejectedAndNothingIsSent(running: Bool) throws {
        try withRoot { root, store in
            try save([workspace("Main"), workspace("Works", badge: "💼")], to: store)
            let before = try Data(contentsOf: store.fileURL)
            let box = Box()
            let env = environment(root, store, running: running, box: box)
            for arguments in [
                ["ws", "switch", "Nope"], ["switch", "Nope"], ["ws", "rename", "Nope", "Lab"], ["ws", "badge", "Nope", "🧪"],
                ["ws", "rm", "Nope"], ["bm", "add", "--ws", "Nope", root.path], ["bm", "rm", "--ws", "Nope", root.path],
            ] {
                let result = FmgrCLIRunner.run(arguments: arguments, env: env)
                #expect(result == FmgrCLIResult(exitCode: 1, stderr: "fmgr: No workspace matches 'Nope' (see fmgr ws list)\n"), "\(arguments)")
            }
            #expect(box.commands.isEmpty)
            #expect(try Data(contentsOf: store.fileURL) == before)
        }
    }

    @Test func knownWorkspaceTargetsAreSentUnchanged() throws {
        try withRoot { root, store in
            try save([workspace("Main"), workspace("Works", badge: "💼")], to: store)
            let box = Box()
            let env = environment(root, store, running: true, box: box)
            for target in ["2", "💼", "works", "Wor"] {
                #expect(FmgrCLIRunner.run(arguments: ["switch", target], env: env) == FmgrCLIResult(exitCode: 0, stdout: "Sent switchWorkspace: \(target)\n"))
            }
            #expect(box.commands.map(\.workspaceQuery) == ["2", "💼", "works", "Wor"])
        }
    }

    @Test func workspaceSavedMomentsLaterIsFoundAndMissingSessionIsNotChecked() throws {
        try withRoot { root, store in
            #expect(FmgrCLIRunner.run(arguments: ["switch", "Lab"], env: environment(root, store, running: true)).exitCode == 0)

            try save([workspace("Main")], to: store)
            let later = SessionSnapshot(workspaces: [workspace("Main"), workspace("Lab")], activeWorkspaceID: UUID(), visitHistory: VisitHistory())
            Thread.detachNewThread { usleep(150_000); try? store.save(later) }
            #expect(FmgrCLIRunner.run(arguments: ["switch", "Lab"], env: environment(root, store, running: true, timeout: 10)).exitCode == 0)
        }
    }

    @Test func everyJSONCommandReportsFailuresTheSameWay() throws {
        try withRoot { root, store in
            try Data("{broken".utf8).write(to: store.fileURL)
            let env = environment(root, store, running: false)
            for arguments in [
                ["ws", "list", "--json"], ["ws", "--json"], ["bm", "list", "--json"], ["bm", "--details", "--json"],
                ["tabs", "--json"], ["recent", "--json"], ["sel", "--json"], ["current", "--json"],
                ["diff", "/nonexistent-a", "/nonexistent-b", "--json"], ["skill", "setup", "--json"], ["tabs", "--bogus", "--json"],
            ] {
                let result = FmgrCLIRunner.run(arguments: arguments, env: env)
                #expect(result.exitCode == 1, "\(arguments)")
                let message = try #require(try error(in: result), "\(arguments)")
                #expect(!message.isEmpty && !message.hasPrefix("fmgr: "), "\(arguments)")
                #expect(result.stderr == "fmgr: \(message)\n" || result.stderr == "\(message)\n", "\(arguments)")
            }
            #expect(FmgrCLIRunner.run(arguments: ["ws", "list"], env: env).stdout.isEmpty)
            #expect(FmgrCLIRunner.run(arguments: ["select", "--", "--json"], env: env).stdout.isEmpty)
        }
    }

    @Test func jumpListPrintsOnePathPerLineAndFailsWithoutMatches() throws {
        try withRoot { root, store in
            var history = VisitHistory()
            history.recordVisit(path: "/tmp/demo-one")
            history.recordVisit(path: "/tmp/demo-two")
            let main = workspace("Main")
            try store.save(SessionSnapshot(workspaces: [main], activeWorkspaceID: main.id, visitHistory: history))
            let env = environment(root, store, running: false)
            let hits = FmgrCLIRunner.run(arguments: ["jump", "demo", "--list"], env: env)
            #expect(hits.exitCode == 0)
            #expect(Set(hits.stdout.split(separator: "\n")) == ["/tmp/demo-one", "/tmp/demo-two"])
            #expect(FmgrCLIRunner.run(arguments: ["jump", "zzqq", "--list"], env: env) == FmgrCLIResult(exitCode: 1, stderr: "fmgr: No matching target for 'zzqq'\n"))
        }
    }

    @Test func bookmarkDetailsIncludeMarkColorLabelAndSection() throws {
        try withRoot { root, store in
            var main = workspace("Main")
            main.addBookmark("/tmp/plain")
            main.addBookmark("/tmp/marked", mark: "active")
            main.addBookmark("/tmp/filed", toSection: "Clients")
            main.setBookmarkLabel("Acme\tAPI", for: "/tmp/filed")
            try store.save(SessionSnapshot(workspaces: [main], activeWorkspaceID: main.id, visitHistory: VisitHistory(), bookmarkMarkColors: ["active": "red"]))
            let env = environment(root, store, running: false)

            #expect(FmgrCLIRunner.run(arguments: ["bm", "list", "--details"], env: env).stdout
                == "/tmp/plain\t\t\t\t\n/tmp/marked\tactive\tred\t\t\n/tmp/filed\t\t\tAcme API\tClients\n")
            let json = FmgrCLIRunner.run(arguments: ["bm", "--json", "--details"], env: env).stdout
            #expect(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: String]] == [
                ["path": "/tmp/plain"], ["path": "/tmp/marked", "mark": "active", "color": "red"],
                ["path": "/tmp/filed", "label": "Acme\tAPI", "section": "Clients"],
            ])
            #expect(FmgrCLIRunner.run(arguments: ["bm", "list"], env: env).stdout == "/tmp/plain\n/tmp/marked\n/tmp/filed\n")
            #expect(FmgrCLIRunner.run(arguments: ["bm", "add", "--details"], env: env).exitCode == 1)
        }
    }

    @Test func skillStatusJSONReportsInstalledOutdatedAndMissing() throws {
        try withRoot { root, store in
            try FileManager.default.createDirectory(at: root.appendingPathComponent(".claude"), withIntermediateDirectories: true)
            let env = environment(root, store, running: false)
            func states() throws -> [String] {
                let result = FmgrCLIRunner.run(arguments: ["skill", "status", "--json"], env: env)
                #expect(result.exitCode == 0)
                let object = try #require(try JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])
                let entries = [try #require(object["canonical"] as? [String: Any])] + (try #require(object["agents"] as? [[String: Any]]))
                return entries.compactMap { $0["state"] as? String }
            }
            #expect(try states() == ["missing", "missing", "missing"])
            _ = try FmgrSkillInstaller.setup(home: root)
            #expect(try states() == ["installed", "installed", "missing"])
            #expect(!FmgrCLIRunner.run(arguments: ["skill", "status"], env: env).stdout.contains("outdated"))

            try Data("fmgr-stub: \"0\"\n".utf8).write(to: FmgrSkillInstaller.canonicalFile(home: root))
            #expect(try states() == ["outdated", "outdated", "missing"])
            #expect(FmgrCLIRunner.run(arguments: ["skill", "status"], env: env).stdout.contains("outdated; run fmgr skill setup"))
        }
    }
}
