import Foundation
import Testing
@testable import FmgrCore

@Suite("FmgrCLISelect")
struct FmgrCLISelectTests {
    private final class Box: @unchecked Sendable { var commands: [RemoteCommand] = [] }

    private struct Fixture {
        let root: URL
        let folder: String
        var store: SessionStore { SessionStore(fileURL: root.appendingPathComponent("session.json")) }
        var liveStateURL: URL { root.appendingPathComponent("live-state.json") }

        init(_ names: [String]) throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-select-\(UUID().uuidString)")
            let work = root.appendingPathComponent("work")
            try FileManager.default.createDirectory(at: work.appendingPathComponent("sub"), withIntermediateDirectories: true)
            for name in names { try Data().write(to: work.appendingPathComponent(name)) }
            folder = DirectoryHistory.normalize(work.path)
        }

        func path(_ name: String) -> String { folder + "/" + name }
        func remove() { try? FileManager.default.removeItem(at: root) }

        func env(_ box: Box = Box(), running: Bool = true, delivers: Bool = true, input: Data = Data(), launch: @escaping @Sendable () -> Bool = { false }) -> FmgrCLIEnvironment {
            FmgrCLIEnvironment(
                store: store, liveStateURL: liveStateURL, currentDirectory: folder, isGUIRunning: { running },
                sendRemote: { box.commands.append($0); return delivers }, launchGUI: launch, readStandardInput: { input }
            )
        }
    }

    @Test func parsesPathsStandardInputAndOptions() throws {
        #expect(try FmgrCLICommand.parse(arguments: ["select", "-n", "-s", "--from", "agent", "--note", "pick", "a", "b"])
            == .select(source: .paths(["a", "b"]), newTab: true, split: true, from: "agent", note: "pick"))
        #expect(try FmgrCLICommand.parse(arguments: ["select", "-0", "-"]) == .select(source: .standardInput(nullDelimited: true), newTab: false, split: false))
        #expect(try FmgrCLICommand.parse(arguments: ["select", "-"]) == .select(source: .standardInput(nullDelimited: false), newTab: false, split: false))
        #expect(try FmgrCLICommand.parse(arguments: ["select", "--", "-n"]) == .select(source: .paths(["-n"]), newTab: false, split: false))
        for bad in [["select"], ["select", "-0"], ["select", "-0", "a"], ["select", "-", "a"], ["select", "--from"], ["select", "--bogus", "a"], ["select", "--"]] {
            #expect(throws: FmgrCLIError.self, "\(bad)") { try FmgrCLICommand.parse(arguments: bad) }
        }
    }

    @Test func splitsInputByBytesAndSkipsEmptyEntries() {
        #expect(FmgrCLISelectActions.splitPaths(Data("a b\0\0c\nd\0".utf8), nullDelimited: true) == ["a b", "c\nd"])
        #expect(FmgrCLISelectActions.splitPaths(Data("a\n\nIcon\r\nb".utf8), nullDelimited: false) == ["a", "Icon\r", "b"])
        #expect(FmgrCLISelectActions.splitPaths(Data(), nullDelimited: true).isEmpty)
    }

    @Test func sendsOneCommandWithResolvedUniquePathsInOrder() throws {
        let fx = try Fixture(["b.txt", "a.txt", "~$draft.docx"]); defer { fx.remove() }
        let box = Box()
        let input = Data("b.txt\0./a.txt\0\0\(fx.path("b.txt"))\0sub/\0~$draft.docx\0sub/../a.txt\0".utf8)
        let result = FmgrCLIRunner.run(arguments: ["select", "-n", "--from", "agent", "-0", "-"], env: fx.env(box, input: input))
        #expect(result == FmgrCLIResult(exitCode: 0, stdout: "Sent select: 4 items in \(fx.folder)\n"))
        #expect(box.commands == [RemoteCommand(
            action: .selectPaths, path: fx.folder,
            selectPaths: ["b.txt", "a.txt", "sub", "~$draft.docx"].map(fx.path), newTab: true, from: "agent"
        )])
        #expect(box.commands.first?.descriptionSummary == "select 4 items in work · agent")
        #expect(!FileManager.default.fileExists(atPath: fx.store.fileURL.path))
    }

    @Test func skipsMissingPathsAndFailsWhenNoneExist() throws {
        let fx = try Fixture(["a.txt"]); defer { fx.remove() }
        let box = Box()
        let partial = FmgrCLIRunner.run(arguments: ["select", "gone.txt", "a.txt"], env: fx.env(box))
        #expect(partial.exitCode == 0)
        #expect(partial.stderr.contains(fx.path("gone.txt")))
        #expect(box.commands.map(\.selectPaths) == [[fx.path("a.txt")]])

        let none = FmgrCLIRunner.run(arguments: ["select"] + (0..<12).map { "gone\($0)" }, env: fx.env(box))
        #expect(none.exitCode == 1)
        #expect(none.stderr.contains("No existing paths") && none.stderr.contains("and 2 more"))
        #expect(FmgrCLIRunner.run(arguments: ["select", "-0", "-"], env: fx.env(box)) == FmgrCLIResult(exitCode: 1, stderr: "fmgr: No paths to select\n"))
        #expect(FmgrCLIRunner.run(arguments: ["select", "/"], env: fx.env(box)).exitCode == 1)
        #expect(FmgrCLIRunner.run(arguments: ["select", "a.txt"], env: fx.env(delivers: false)).exitCode == 1)
        #expect(box.commands.count == 1)
    }

    @Test func requiresOneParentFolderButAcceptsSymlinkedSpelling() throws {
        let fx = try Fixture(["a.txt", "b.txt"]); defer { fx.remove() }
        try Data().write(to: URL(fileURLWithPath: fx.path("sub/c.txt")))
        let box = Box()
        let mixed = FmgrCLIRunner.run(arguments: ["select", "a.txt", "sub/c.txt"], env: fx.env(box))
        #expect(mixed.exitCode == 1)
        #expect(mixed.stderr.contains("share the same parent folder; found multiple folders"))
        #expect(box.commands.isEmpty)

        let link = fx.root.appendingPathComponent("link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: fx.folder)
        #expect(FmgrCLIRunner.run(arguments: ["select", "a.txt", link + "/b.txt", link + "/a.txt"], env: fx.env(box)).exitCode == 0)
        #expect(box.commands.last?.selectPaths == [fx.path("a.txt"), fx.path("b.txt")])
    }

    @Test func keepsBrokenLinksAndMatchesNamesAcrossNormalizationAndCase() throws {
        let fx = try Fixture(["Report.txt", "\u{D55C}.txt"]); defer { fx.remove() }
        try FileManager.default.createSymbolicLink(atPath: fx.path("broken"), withDestinationPath: "nowhere")
        let target = try FmgrCLISelectActions.resolveTarget(["broken", "\u{D55C}.txt", "\u{1112}\u{1161}\u{11AB}.txt"], cwd: fx.folder)
        #expect(target.paths.map(SelectionPatternMatcher.canonicalPathKey) == [fx.path("broken"), fx.path("\u{D55C}.txt")].map(SelectionPatternMatcher.canonicalPathKey))
        guard FileManager.default.fileExists(atPath: fx.path("REPORT.TXT")) else { return } // case-sensitive volume
        #expect(try FmgrCLISelectActions.resolveTarget(["REPORT.TXT", "Report.txt"], cwd: fx.folder).paths == [fx.path("Report.txt")])
    }

    @Test func offlineSelectLaunchesThenSendsTheWholeSet() throws {
        let fx = try Fixture(["a.txt", "b.txt"]); defer { fx.remove() }
        let box = Box(), liveURL = fx.liveStateURL
        let env = fx.env(box, running: false, launch: {
            let state = LiveStateSnapshot(
                pid: ProcessInfo.processInfo.processIdentifier, workspaceIndex: 0, workspaceName: "Main", workspaceBadge: nil,
                splitEnabled: false, activePane: .left, leftPath: nil, rightPath: nil, activePath: nil, selectedPaths: []
            )
            return (try? LiveStateStore.save(state, to: liveURL)) != nil
        })
        #expect(FmgrCLIRunner.run(arguments: ["select", "-n", "a.txt", "b.txt"], env: env).exitCode == 0)
        // The tab was already created in the saved session.
        #expect(box.commands == [RemoteCommand(action: .selectPaths, path: fx.folder, selectPaths: [fx.path("a.txt"), fx.path("b.txt")])])
        let tab = try #require(fx.store.load()?.workspaces[0].leftPane.activeTab)
        #expect(tab.currentPath == fx.folder && tab.selectedPath == fx.path("a.txt"))
    }

    @Test func offlineSelectReportsWhenTheAppDoesNotStart() throws {
        let fx = try Fixture(["a.txt", "b.txt"]); defer { fx.remove() }
        let box = Box()
        let failed = FmgrCLIRunner.run(arguments: ["select", "a.txt", "b.txt"], env: fx.env(box, running: false))
        #expect(failed.exitCode == 1 && failed.stderr.contains("only the first item"))
        #expect(box.commands.isEmpty)
        #expect(FmgrCLIRunner.run(arguments: ["select", "a.txt"], env: fx.env(box, running: false)).exitCode == 0)
    }

    @Test func remoteCommandDecodesPayloadWithoutSelectPaths() throws {
        let old = Data(#"{"action":"open","path":"/work","newTab":false,"split":false}"#.utf8)
        #expect(try JSONDecoder().decode(RemoteCommand.self, from: old) == RemoteCommand(action: .open, path: "/work"))
        let command = RemoteCommand(action: .selectPaths, path: "/work", selectPaths: ["/work/a"])
        #expect(try JSONDecoder().decode(RemoteCommand.self, from: JSONEncoder().encode(command)) == command)
        #expect(command.descriptionSummary == "select a")
    }
}
