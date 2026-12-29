import Foundation
import Testing
@testable import FmgrCore

struct FmgrCLITests {
    @Test func parsesCoreCommandsAndRejectsUnknownFlags() throws {
        #expect(try FmgrCLICommand.parse(arguments: ["--help"]) == .help)
        #expect(try FmgrCLICommand.parse(arguments: ["--version"]) == .version)
        #expect(try FmgrCLICommand.parse(arguments: ["."], currentDirectory: "/tmp/cwd") == .open(path: "/tmp/cwd", newTab: false, split: false, from: nil, note: nil))
        #expect(try FmgrCLICommand.parse(arguments: ["-s", "-n", "/tmp/a"]) == .open(path: "/tmp/a", newTab: true, split: true, from: nil, note: nil))
        #expect(try FmgrCLICommand.parse(arguments: ["j", "proj", "--list", "-n", "5"]) == .jump(query: "proj", list: true, open: false, limit: 5))
        #expect(try FmgrCLICommand.parse(arguments: ["recent", "--json", "-n", "3"]) == .recent(limit: 3, json: true))
        #expect(try FmgrCLICommand.parse(arguments: ["tabs", "--all", "--json"]) == .tabs(all: true, json: true))
        #expect(try FmgrCLICommand.parse(arguments: ["tab", "close", "2"]) == .tabClose(index: 2))
        #expect(try FmgrCLICommand.parse(arguments: ["tab", "pin"]) == .tabPin)
        #expect(try FmgrCLICommand.parse(arguments: ["tab", "reset"]) == .tabReset)
        #expect(try FmgrCLICommand.parse(arguments: ["ws", "new", "Lab", "--badge", "🧪"]) == .workspaceNew(name: "Lab", badge: "🧪"))
        #expect(try FmgrCLICommand.parse(arguments: ["ws", "badge", "Lab", "clear"]) == .workspaceBadge(target: "Lab", badge: nil))
        #expect(try FmgrCLICommand.parse(arguments: ["ws", "rename", "Lab", "Experiments"]) == .workspaceRename(target: "Lab", newName: "Experiments"))
        #expect(try FmgrCLICommand.parse(arguments: ["ws", "rm", "Lab"]) == .workspaceRemove(target: "Lab"))
        #expect(try FmgrCLICommand.parse(arguments: ["switch", "2"]) == .workspaceSwitch(query: "2"))
        #expect(try FmgrCLICommand.parse(arguments: ["bm", "add"], currentDirectory: "/tmp/x") == .bookmarkAdd(path: "/tmp/x"))
        #expect(try FmgrCLICommand.parse(arguments: ["bm", "rm"], currentDirectory: "/tmp/x") == .bookmarkRemove(path: "/tmp/x"))
        #expect(throws: FmgrCLIError.self) { _ = try FmgrCLICommand.parse(arguments: ["--bogus"]) }
        #expect(throws: FmgrCLIError.self) { _ = try FmgrCLICommand.parse(arguments: ["info", "."]) }
        let lsAttempt = FmgrCLIRunner.run(arguments: ["ls"], env: FmgrCLIEnvironment(store: SessionStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-none-\(UUID().uuidString).json")), currentDirectory: "/nonexistent-\(UUID().uuidString)"))
        #expect(lsAttempt.exitCode == 1)
    }

    @Test func offlineReadAndContextMutationsAgainstTempStore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-\(UUID().uuidString)")
        let dirA = root.appendingPathComponent("alpha")
        let dirB = root.appendingPathComponent("beta")
        try FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storeURL = root.appendingPathComponent("session.json")
        let store = SessionStore(fileURL: storeURL)
        let ws = WorkspaceState(
            name: "Main",
            leftPane: PaneState(tabs: [TabState(path: dirA.path)]),
            rightPane: PaneState(tabs: [TabState(path: dirA.path)]),
            pinnedFolders: [dirA.path]
        )
        var history = VisitHistory()
        history.recordVisit(path: dirA.path)
        history.recordVisit(path: dirB.path)
        try store.save(SessionSnapshot(workspaces: [ws], activeWorkspaceID: ws.id, visitHistory: history))

        final class Flag: @unchecked Sendable { var launched = false }
        let flag = Flag()
        let env = FmgrCLIEnvironment(store: store, currentDirectory: root.path, isGUIRunning: { false }, launchGUI: { flag.launched = true; return true })

        let jump = FmgrCLIRunner.run(arguments: ["j", "bet"], env: env)
        #expect(jump.exitCode == 0)
        #expect(jump.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == DirectoryHistory.normalize(dirB.path))

        let bmAdd = FmgrCLIRunner.run(arguments: ["bm", "add", dirB.path], env: env)
        #expect(bmAdd.exitCode == 0)
        #expect(store.load()?.workspaces[0].pinnedFolders.contains(DirectoryHistory.normalize(dirB.path)) == true)

        let wsNew = FmgrCLIRunner.run(arguments: ["ws", "new", "Works", "--badge", "💼"], env: env)
        #expect(wsNew.exitCode == 0)
        #expect(store.load()?.workspaces.count == 2)
        #expect(store.load()?.workspaces[1].badge == "💼")

        let wsListJSON = FmgrCLIRunner.run(arguments: ["ws", "list", "--json"], env: env)
        #expect(wsListJSON.exitCode == 0)
        let decodedWS = try JSONSerialization.jsonObject(with: Data(wsListJSON.stdout.utf8)) as? [[String: Any]]
        #expect(decodedWS?.count == 2)

        let openRes = FmgrCLIRunner.run(arguments: ["open", dirB.path, "-n"], env: env)
        #expect(openRes.exitCode == 0)
        #expect(flag.launched == true)
        #expect(store.load()?.workspaces[1].leftPane.tabs.count == 2)

        #expect(FmgrCLIRunner.run(arguments: ["tab", "pin"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["tab", "close"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["reopen"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["ws", "badge", "Works", "clear"], env: env).exitCode == 0)
        #expect(store.load()?.workspaces[1].badge == nil)
        #expect(FmgrCLIRunner.run(arguments: ["ws", "rm", "Works"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["ws", "rm", "Main"], env: env).exitCode == 1)
    }

    @Test func runningGUIModeEmitsRemoteCommandWithoutOverwritingStore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-live-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let storeURL = root.appendingPathComponent("session.json")
        let store = SessionStore(fileURL: storeURL)
        final class Box: @unchecked Sendable { var commands: [RemoteCommand] = [] }
        let box = Box()

        let env = FmgrCLIEnvironment(
            store: store,
            currentDirectory: dir.path,
            isGUIRunning: { true },
            sendRemote: { box.commands.append($0); return true },
            launchGUI: { false }
        )

        #expect(FmgrCLIRunner.run(arguments: ["open", dir.path, "-s"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["ws", "new", "Design", "--badge", "🎨"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["tab", "pin"], env: env).exitCode == 0)

        #expect(box.commands.count == 4)
        #expect(box.commands[0] == RemoteCommand(action: .open, path: DirectoryHistory.normalize(dir.path), newTab: false, split: true))
        #expect(box.commands[1].action == .addBookmark)
        #expect(box.commands[2] == RemoteCommand(action: .newWorkspace, workspaceQuery: nil, name: "Design", badge: "🎨"))
        #expect(box.commands[3].action == .pinTab)
        #expect(!FileManager.default.fileExists(atPath: storeURL.path))
    }

    @Test func openingFilePathSelectsFileInParentAndBookmarkUsesParent() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-file-\(UUID().uuidString)")
        let file = root.appendingPathComponent("target.txt")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("hi".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: root) }

        let parentPath = DirectoryHistory.normalize(root.path)
        let filePath = DirectoryHistory.normalize(file.path)
        let storeURL = root.appendingPathComponent("session.json")
        let store = SessionStore(fileURL: storeURL)
        let offlineEnv = FmgrCLIEnvironment(store: store, currentDirectory: root.path, isGUIRunning: { false }, launchGUI: { true })

        let openRes = FmgrCLIRunner.run(arguments: ["open", file.path, "-n"], env: offlineEnv)
        #expect(openRes.exitCode == 0)
        let loaded = try #require(store.load())
        let activeTab = try #require(loaded.workspaces[0].leftPane.activeTab)
        #expect(activeTab.currentPath == parentPath)
        #expect(activeTab.selectedPath == filePath)

        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", file.path], env: offlineEnv).exitCode == 0)
        #expect(store.load()?.workspaces[0].pinnedFolders.contains(parentPath) == true)

        final class Box: @unchecked Sendable { var last: RemoteCommand? }
        let box = Box()
        let liveEnv = FmgrCLIEnvironment(store: store, currentDirectory: root.path, isGUIRunning: { true }, sendRemote: { box.last = $0; return true })
        #expect(FmgrCLIRunner.run(arguments: [file.path, "-n"], env: liveEnv).exitCode == 0)
        #expect(box.last?.path == parentPath)
        #expect(box.last?.selectPath == filePath)
        #expect(box.last?.newTab == true)
    }

    @Test func readCommandsEmitActivityPingWhenGUIRunningAndHelpVersionDoNot() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-ping-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let ws = WorkspaceState(name: "Main", leftPane: PaneState(tabs: [TabState(path: dir.path)]), rightPane: PaneState(tabs: [TabState(path: dir.path)]), pinnedFolders: [dir.path])
        var history = VisitHistory(); history.recordVisit(path: dir.path)
        try store.save(SessionSnapshot(workspaces: [ws], activeWorkspaceID: ws.id, visitHistory: history))

        final class Box: @unchecked Sendable { var commands: [RemoteCommand] = [] }
        let box = Box()
        let env = FmgrCLIEnvironment(store: store, currentDirectory: dir.path, isGUIRunning: { true }, sendRemote: { box.commands.append($0); return true })

        #expect(FmgrCLIRunner.run(arguments: ["--help"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["--version"], env: env).exitCode == 0)
        #expect(box.commands.isEmpty)

        #expect(FmgrCLIRunner.run(arguments: ["ws"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["bm"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["tabs"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["recent"], env: env).exitCode == 0)
        #expect(FmgrCLIRunner.run(arguments: ["j", "work"], env: env).exitCode == 0)

        #expect(box.commands.count == 5)
        #expect(box.commands.allSatisfy { $0.action == .activityPing })
        #expect(box.commands.map(\.descriptionSummary) == ["ws list", "bm list", "tabs", "recent", "j work"])
    }

    @Test func offlineCommandsRefuseToOverwriteCorruptSession() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-corrupt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let original = Data("{broken".utf8)
        try original.write(to: store.fileURL)
        let env = FmgrCLIEnvironment(store: store, currentDirectory: root.path)

        let commands = [
            ["bm", "add", root.path], ["bm", "add", "--mark", "active", root.path], ["bm", "rm", root.path],
            ["bm", "list"], ["ws", "new", "Lab"], ["open", root.path], ["diff", root.path, root.path],
        ]
        for arguments in commands {
            let result = FmgrCLIRunner.run(arguments: arguments, env: env)
            #expect(result.exitCode == 1, "\(arguments)")
            #expect(result.stderr.contains(store.fileURL.path), "\(arguments)")
        }
        #expect(try Data(contentsOf: store.fileURL) == original)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["session.json", "session.json.lock"])
    }

    @Test func bookmarkRemoveResolvesFilesAndReportsWhenNothingWasRemoved() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-rm-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = dir.appendingPathComponent("notes.txt")
        try Data("hi".utf8).write(to: file)
        let dirPath = DirectoryHistory.normalize(dir.path)
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let ws = WorkspaceState(name: "Main", leftPane: PaneState(tabs: [TabState(path: "/")]), rightPane: PaneState(tabs: [TabState(path: "/")]), pinnedFolders: [dirPath])
        try store.save(SessionSnapshot(workspaces: [ws], activeWorkspaceID: ws.id, visitHistory: VisitHistory()))
        let env = FmgrCLIEnvironment(store: store, currentDirectory: root.path)

        final class Box: @unchecked Sendable { var last: RemoteCommand? }
        let box = Box()
        let liveEnv = FmgrCLIEnvironment(store: store, currentDirectory: root.path, isGUIRunning: { true }, sendRemote: { box.last = $0; return true })
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", file.path], env: liveEnv).exitCode == 0)
        #expect(box.last == RemoteCommand(action: .removeBookmark, path: dirPath))

        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", file.path], env: env) == FmgrCLIResult(exitCode: 0, stdout: "Removed bookmark \(dirPath)\n"))
        #expect(store.load()?.workspaces[0].pinnedFolders == [])
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", file.path], env: env) == FmgrCLIResult(exitCode: 0, stdout: "Not bookmarked: \(dirPath)\n"))

        // A bookmark whose folder is gone can still be removed by its path.
        #expect(FmgrCLIRunner.run(arguments: ["bm", "add", dir.path], env: env).exitCode == 0)
        try FileManager.default.removeItem(at: dir)
        #expect(FmgrCLIRunner.run(arguments: ["bm", "rm", dir.path], env: env).stdout == "Removed bookmark \(dirPath)\n")
        #expect(store.load()?.workspaces[0].pinnedFolders == [])
    }

    @Test func diffFailsWhenRunningAppDoesNotReceiveCommand() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-diff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let env = FmgrCLIEnvironment(store: SessionStore(fileURL: root.appendingPathComponent("session.json")), currentDirectory: root.path, isGUIRunning: { true }, sendRemote: { _ in false })

        let result = FmgrCLIRunner.run(arguments: ["diff", root.path, root.path], env: env)
        #expect(result == FmgrCLIResult(exitCode: 1, stderr: "fmgr: failed to deliver command to running app\n"))
        // The activity ping stays best-effort: --json still returns its result.
        #expect(FmgrCLIRunner.run(arguments: ["diff", root.path, root.path, "--json"], env: env).exitCode == 0)
    }

    @Test func concurrentOfflineBookmarkAddsKeepEveryEdit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-lock-\(UUID().uuidString)")
        let dirs = (0..<12).map { root.appendingPathComponent("dir\($0)").path }
        for dir in dirs { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let env = FmgrCLIEnvironment(store: store, currentDirectory: root.path)

        DispatchQueue.concurrentPerform(iterations: dirs.count) { idx in
            _ = FmgrCLIRunner.run(arguments: ["bm", "add", dirs[idx]], env: env)
        }

        let saved = Set(try #require(store.load()).workspaces[0].pinnedFolders)
        #expect(saved.isSuperset(of: dirs.map(DirectoryHistory.normalize)))
    }

    @Test func offlineMutationReportsBusySessionInsteadOfWaitingForever() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cli-busy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))

        _ = try FmgrCLIOfflineActions.withSessionLock(store) {
            #expect(throws: FmgrCLIError.self) {
                try FmgrCLIOfflineActions.withSessionLock(store, timeoutSeconds: 0.05) {}
            }
        }
        #expect(try FmgrCLIOfflineActions.withSessionLock(store, timeoutSeconds: 0.05) { 1 } == 1)
    }
}
