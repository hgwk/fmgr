import Foundation
import Testing
@testable import FmgrCore

struct LiveStateAndCLITests {
    @Test func liveStateStoreRoundTripOwnershipAndLiveness() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-livestate-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fileURL = root.appendingPathComponent("live-state.json")
        let myPID = ProcessInfo.processInfo.processIdentifier

        #expect(LiveStateStore.isProcessAlive(pid: myPID))
        #expect(!LiveStateStore.isProcessAlive(pid: -1))
        #expect(!LiveStateStore.isProcessAlive(pid: 999_999))

        let snap = LiveStateSnapshot(
            pid: myPID,
            workspaceIndex: 1,
            workspaceName: "Works",
            workspaceBadge: "💼",
            splitEnabled: true,
            activePane: .right,
            leftPath: "/tmp/left",
            rightPath: "/tmp/right",
            activePath: "/tmp/right",
            selectedPaths: ["/tmp/right/a.txt", "/tmp/right/b.txt"]
        )
        try LiveStateStore.save(snap, to: fileURL)
        #expect(LiveStateStore.loadIfRunning(from: fileURL)?.selectedPaths == snap.selectedPaths)

        LiveStateStore.removeIfOwned(by: myPID + 123, at: fileURL)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))
        LiveStateStore.removeIfOwned(by: myPID, at: fileURL)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test func parsesCurrentAndSelectionCommandsAndRejectsBadFlags() throws {
        #expect(try FmgrCLICommand.parse(arguments: ["current"]) == .current(json: false))
        #expect(try FmgrCLICommand.parse(arguments: ["current", "--json"]) == .current(json: true))
        #expect(try FmgrCLICommand.parse(arguments: ["selection"]) == .selection(nullDelimited: false, json: false))
        #expect(try FmgrCLICommand.parse(arguments: ["sel", "--null"]) == .selection(nullDelimited: true, json: false))
        #expect(try FmgrCLICommand.parse(arguments: ["sel", "-0"]) == .selection(nullDelimited: true, json: false))
        #expect(try FmgrCLICommand.parse(arguments: ["selection", "--json"]) == .selection(nullDelimited: false, json: true))
        #expect(throws: FmgrCLIError.self) { _ = try FmgrCLICommand.parse(arguments: ["sel", "-0", "--json"]) }
        #expect(throws: FmgrCLIError.self) { _ = try FmgrCLICommand.parse(arguments: ["current", "--bogus"]) }
    }

    @Test func currentAndSelectionOutputRunningAndDeadStates() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-livestate-cli-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let liveURL = root.appendingPathComponent("live-state.json")
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let env = FmgrCLIEnvironment(store: store, liveStateURL: liveURL, currentDirectory: root.path, isGUIRunning: { false })

        // Missing file -> exit 1 without launching GUI.
        let missingJSON = FmgrCLIRunner.run(arguments: ["current", "--json"], env: env)
        #expect(missingJSON.exitCode == 1)
        #expect(missingJSON.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "{\"error\":\"fmgr is not running\",\"running\":false}")
        #expect(missingJSON.stderr == "fmgr is not running\n")
        let missingPlain = FmgrCLIRunner.run(arguments: ["current"], env: env)
        #expect(missingPlain.exitCode == 1 && missingPlain.stderr.contains("not running"))
        #expect(FmgrCLIRunner.run(arguments: ["selection"], env: env).exitCode == 1)

        // Dead PID -> treated as not running.
        try LiveStateStore.save(LiveStateSnapshot(pid: 999_999, workspaceIndex: 0, workspaceName: "Main", workspaceBadge: nil, splitEnabled: false, activePane: .left, leftPath: "/tmp", rightPath: nil, activePath: "/tmp", selectedPaths: ["/tmp/x"]), to: liveURL)
        #expect(FmgrCLIRunner.run(arguments: ["selection"], env: env).exitCode == 1)

        // Live PID with multiple selected items.
        let myPID = ProcessInfo.processInfo.processIdentifier
        try LiveStateStore.save(LiveStateSnapshot(pid: myPID, workspaceIndex: 0, workspaceName: "Works", workspaceBadge: "💼", splitEnabled: false, activePane: .left, leftPath: "/tmp/dir", rightPath: nil, activePath: "/tmp/dir", selectedPaths: ["/tmp/dir/one.txt", "/tmp/dir/two.txt"]), to: liveURL)

        let curJSON = FmgrCLIRunner.run(arguments: ["current", "--json"], env: env)
        #expect(curJSON.exitCode == 0)
        let obj = try JSONSerialization.jsonObject(with: Data(curJSON.stdout.utf8)) as? [String: Any]
        #expect(obj?["running"] as? Bool == true)
        #expect(obj?["workspaceName"] as? String == "Works")
        #expect((obj?["selectedPaths"] as? [String])?.count == 2)

        #expect(FmgrCLIRunner.run(arguments: ["current"], env: env).stdout.contains("Workspace: 1. 💼 Works"))
        #expect(FmgrCLIRunner.run(arguments: ["sel", "-0"], env: env).stdout == "/tmp/dir/one.txt\0/tmp/dir/two.txt\0")
        #expect(FmgrCLIRunner.run(arguments: ["sel"], env: env).stdout == "/tmp/dir/one.txt\n/tmp/dir/two.txt\n")

        let selJSON = FmgrCLIRunner.run(arguments: ["selection", "--json"], env: env)
        #expect((try JSONSerialization.jsonObject(with: Data(selJSON.stdout.utf8)) as? [String]) == ["/tmp/dir/one.txt", "/tmp/dir/two.txt"])

        // Empty selection.
        try LiveStateStore.save(LiveStateSnapshot(pid: myPID, workspaceIndex: 0, workspaceName: "Works", workspaceBadge: nil, splitEnabled: false, activePane: .left, leftPath: "/tmp/dir", rightPath: nil, activePath: "/tmp/dir", selectedPaths: []), to: liveURL)
        #expect(FmgrCLIRunner.run(arguments: ["sel", "-0"], env: env).stdout == "")
        #expect(FmgrCLIRunner.run(arguments: ["sel", "--json"], env: env).stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "[\n\n]" || FmgrCLIRunner.run(arguments: ["sel", "--json"], env: env).stdout.contains("[]"))
    }

    @Test func pathCopyFormatterNormalizesNFDToNFC() {
        let nfd = "/Users/demo/프로젝트/보고서.pdf"
        let nfc = "/Users/demo/프로젝트/보고서.pdf"
        let result = PathCopyFormatter.agentPathsText(for: [URL(fileURLWithPath: nfd), URL(fileURLWithPath: "/tmp/a.txt")])
        #expect(result == "\(nfc)\n/tmp/a.txt")
    }
}
