import Foundation
import Testing
@testable import FmgrCore

@Suite("FmgrSkillInstaller and CLI skill command")
struct FmgrSkillTests {
    private func makeTempHome() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-skill-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("setup, status, and remove are idempotent across agent directories")
    func setupStatusRemoveLifecycle() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let fm = FileManager.default
        let claudeDir = home.appendingPathComponent(".claude", isDirectory: true)
        let geminiDir = home.appendingPathComponent(".gemini", isDirectory: true)
        try fm.createDirectory(at: claudeDir, withIntermediateDirectories: true)

        let env = FmgrCLIEnvironment(
            store: SessionStore(fileURL: home.appendingPathComponent("session.json")),
            liveStateURL: home.appendingPathComponent("live-state.json"),
            homeDirectory: home,
            launchGUI: { Issue.record("skill command must never launch GUI"); return false }
        )

        // Initial setup with only ~/.claude present.
        let first = FmgrCLIRunner.run(arguments: ["skill", "setup"], env: env)
        #expect(first.exitCode == 0)
        #expect(first.stderr.isEmpty)

        let st1 = FmgrSkillInstaller.status(home: home)
        #expect(st1.canonical.state == .installed)
        #expect(st1.links[0].state == .installed)
        #expect(st1.links[1].state == .missing)

        let stub = try String(contentsOf: FmgrSkillInstaller.canonicalFile(home: home), encoding: .utf8)
        #expect(stub.contains("fmgr-stub: \"1\""))
        #expect(stub.contains("fmgr skill show"))

        // Re-running setup is idempotent.
        let second = FmgrCLIRunner.run(arguments: ["skill", "setup"], env: env)
        #expect(second.exitCode == 0)
        #expect(second.stderr.isEmpty)

        // Adding ~/.gemini and re-running setup links Gemini too.
        try fm.createDirectory(at: geminiDir, withIntermediateDirectories: true)
        let third = FmgrCLIRunner.run(arguments: ["skill", "setup"], env: env)
        #expect(third.exitCode == 0)
        let st2 = FmgrSkillInstaller.status(home: home)
        #expect(st2.links[0].state == .installed)
        #expect(st2.links[1].state == .installed)

        let statusOut = FmgrCLIRunner.run(arguments: ["skill"], env: env)
        #expect(statusOut.exitCode == 0)
        #expect(statusOut.stdout.contains("installed Canonical"))

        // Remove cleans canonical + both symlinks cleanly.
        let removed = FmgrCLIRunner.run(arguments: ["skill", "remove"], env: env)
        #expect(removed.exitCode == 0)
        #expect(removed.stderr.isEmpty)
        let st3 = FmgrSkillInstaller.status(home: home)
        #expect(st3.canonical.state == .missing)
        #expect(st3.links.allSatisfy { $0.state == .missing })

        // Re-running remove is idempotent.
        let removedAgain = FmgrCLIRunner.run(arguments: ["skill", "remove"], env: env)
        #expect(removedAgain.exitCode == 0)
        #expect(removedAgain.stdout.contains("nothing to remove"))
    }

    @Test("conflict safety preserves unrelated agent skill directory and non-stub SKILL.md")
    func conflictSafety() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let fm = FileManager.default
        let foreignDir = home.appendingPathComponent(".claude/skills/fmgr", isDirectory: true)
        let marker = foreignDir.appendingPathComponent("custom.txt")
        try fm.createDirectory(at: foreignDir, withIntermediateDirectories: true)
        try Data("keep-me".utf8).write(to: marker)

        let setupRes = try FmgrSkillInstaller.setup(home: home)
        #expect(setupRes.canonicalInstalled)
        #expect(setupRes.warnings.count == 1)
        #expect(fm.fileExists(atPath: marker.path))
        #expect(FmgrSkillInstaller.status(home: home).links[0].state == .conflict)

        let removeRes = try FmgrSkillInstaller.remove(home: home)
        #expect(removeRes.warnings.count == 1)
        #expect(fm.fileExists(atPath: marker.path))

        // Unmanaged canonical SKILL.md (missing fmgr-stub marker) is also preserved.
        let canonFile = FmgrSkillInstaller.canonicalFile(home: home)
        try fm.createDirectory(at: canonFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("custom manual skill".utf8).write(to: canonFile)

        let blockedSetup = try FmgrSkillInstaller.setup(home: home)
        #expect(!blockedSetup.canonicalInstalled)
        #expect(try String(contentsOf: canonFile, encoding: .utf8) == "custom manual skill")

        let blockedRemove = try FmgrSkillInstaller.remove(home: home)
        #expect(blockedRemove.warnings.contains(where: { $0.contains(canonFile.deletingLastPathComponent().path) }))
        #expect(fm.fileExists(atPath: canonFile.path))
    }

    @Test("CLI parser handles skill subcommands and rejects invalid usage")
    func cliParsing() throws {
        #expect(try FmgrCLICommand.parse(arguments: ["skill"]) == .skill(.status))
        #expect(try FmgrCLICommand.parse(arguments: ["skill", "setup"]) == .skill(.setup))
        #expect(try FmgrCLICommand.parse(arguments: ["skill", "status"]) == .skill(.status))
        #expect(try FmgrCLICommand.parse(arguments: ["skill", "remove"]) == .skill(.remove))
        #expect(try FmgrCLICommand.parse(arguments: ["skill", "show"]) == .skill(.show))
        #expect(throws: FmgrCLIError.self) {
            _ = try FmgrCLICommand.parse(arguments: ["skill", "unknown"])
        }
        #expect(throws: FmgrCLIError.self) {
            _ = try FmgrCLICommand.parse(arguments: ["skill", "setup", "extra"])
        }
    }

    @Test("skill show prints agent guide without personal paths")
    func showGuideContent() {
        let env = FmgrCLIEnvironment(launchGUI: { Issue.record("must not launch GUI"); return false })
        let result = FmgrCLIRunner.run(arguments: ["skill", "show"], env: env)
        #expect(result.exitCode == 0)
        #expect(result.stdout.contains("fmgr current --json"))
        #expect(result.stdout.contains("fmgr -n"))
        #expect(!result.stdout.contains("/Users/"))
        for required in ["fmgr diff [-r]", "truncated", "--from <agent>", "--note", "--ws-exact", "--mark <tag>", "except the `--mark` lifecycle"] {
            #expect(result.stdout.contains(required), "skill guide is missing \(required)")
        }
    }

    @Test("CLI version matches CFBundleShortVersionString in Info.plist")
    func versionMatchesInfoPlist() throws {
        let plistURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: plistURL), format: nil) as? [String: Any]
        #expect(plist?["CFBundleShortVersionString"] as? String == FmgrCLICommand.versionString)
    }
}
