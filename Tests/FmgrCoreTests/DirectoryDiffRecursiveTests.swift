import Foundation
import Testing
@testable import FmgrCore

@Suite("DirectoryDiffRecursive and CLI diff -r")
struct DirectoryDiffRecursiveTests {
    @Test("compares nested subtrees, ignores default noise dirs, rolls up folder badges, and avoids symlink cycles")
    func recursiveSubtreeDiffAndSymlinkSafety() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-rdiff-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        try fm.createDirectory(at: dirA.appendingPathComponent("docs/sub"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB.appendingPathComponent("docs/sub"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirA.appendingPathComponent("same"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB.appendingPathComponent("same"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirA.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirA.appendingPathComponent("node_modules/pkg"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let tOld = Date(timeIntervalSince1970: 1_700_000_000)
        let tNew = tOld.addingTimeInterval(60)

        try Data("same-body".utf8).write(to: dirA.appendingPathComponent("same/ok.txt"))
        try Data("same-body".utf8).write(to: dirB.appendingPathComponent("same/ok.txt"))
        try fm.setAttributes([.modificationDate: tOld], ofItemAtPath: dirA.appendingPathComponent("same/ok.txt").path)
        try fm.setAttributes([.modificationDate: tOld], ofItemAtPath: dirB.appendingPathComponent("same/ok.txt").path)

        try Data("left-only".utf8).write(to: dirA.appendingPathComponent("docs/sub/onlyA.md"))
        try Data("right-only".utf8).write(to: dirB.appendingPathComponent("docs/sub/onlyB.md"))
        try Data("v2".utf8).write(to: dirA.appendingPathComponent("docs/report.md"))
        try Data("v1".utf8).write(to: dirB.appendingPathComponent("docs/report.md"))
        try fm.setAttributes([.modificationDate: tNew], ofItemAtPath: dirA.appendingPathComponent("docs/report.md").path)
        try fm.setAttributes([.modificationDate: tOld], ofItemAtPath: dirB.appendingPathComponent("docs/report.md").path)

        // Ignored noise dirs/files must not appear in summary.
        try Data("ignored".utf8).write(to: dirA.appendingPathComponent(".git/HEAD"))
        try Data("ignored".utf8).write(to: dirA.appendingPathComponent("node_modules/pkg/index.js"))
        try Data("ignored".utf8).write(to: dirA.appendingPathComponent(".DS_Store"))

        // Symlink cycle must not hang or recurse infinitely.
        try fm.createSymbolicLink(at: dirA.appendingPathComponent("docs/loop"), withDestinationURL: dirA)

        let result = DirectoryDiffRecursive.compare(leftRoot: dirA, rightRoot: dirB)
        #expect(!result.summary.truncated)
        #expect(result.summary.identical == ["same/ok.txt"])
        #expect(result.summary.leftNewer == ["docs/report.md"])
        #expect(result.summary.leftOnly.contains("docs/sub/onlyA.md"))
        #expect(result.summary.rightOnly == ["docs/sub/onlyB.md"])
        #expect(!result.summary.leftOnly.contains { $0.contains(".git") || $0.contains("node_modules") || $0.contains(".DS_Store") })
        #expect(result.leftTopLevelBadges["same"] == .identical)
        #expect(result.rightTopLevelBadges["same"] == .identical)
        #expect(result.leftTopLevelBadges["docs"] == .different)
        #expect(result.rightTopLevelBadges["docs"] == .different)
    }

    @Test("enforces maxEntries cap with truncated flag and rolls up directional folder badges")
    func truncationAndDirectionalRollup() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-rdiff-cap-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        try fm.createDirectory(at: dirA.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB.appendingPathComponent("notes"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        for i in 1...6 {
            try Data("x".utf8).write(to: dirA.appendingPathComponent("notes/f\(i).txt"))
        }
        let capped = DirectoryDiffRecursive.compare(leftRoot: dirA, rightRoot: dirB, options: RecursiveDiffOptions(maxEntries: 3))
        #expect(capped.summary.truncated)
        #expect(capped.summary.truncationReason?.contains("maxEntries") == true)
        #expect(capped.summary.compactText.contains("[truncated]"))

        let topA = [FileEntry(url: dirA.appendingPathComponent("notes"), name: "notes", isDirectory: true)]
        let topB = [FileEntry(url: dirB.appendingPathComponent("notes"), name: "notes", isDirectory: true)]
        let summary = RecursiveDiffSummary(leftOnly: ["notes/extra.md"], rightOnly: [], leftNewer: [], rightNewer: [], different: [], identical: [])
        let rolled = DirectoryDiffRecursive.rollUpTopLevelBadges(leftTopEntries: topA, rightTopEntries: topB, summary: summary)
        #expect(rolled.leftBadges["notes"] == .newerHere)
        #expect(rolled.rightBadges["notes"] == .olderHere)
    }

    @Test("tracks maxEntries independently per side so left cap does not starve right scan")
    func perSideMaxEntriesDoesNotStarveRightScan() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-rdiff-perside-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        try fm.createDirectory(at: dirA.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB.appendingPathComponent("notes"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let ts = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 1...5 {
            let fileA = dirA.appendingPathComponent("notes/f\(i).txt")
            let fileB = dirB.appendingPathComponent("notes/f\(i).txt")
            try Data("same".utf8).write(to: fileA)
            try Data("same".utf8).write(to: fileB)
            try fm.setAttributes([.modificationDate: ts], ofItemAtPath: fileA.path)
            try fm.setAttributes([.modificationDate: ts], ofItemAtPath: fileB.path)
        }

        let bothCapped = DirectoryDiffRecursive.compare(
            leftRoot: dirA,
            rightRoot: dirB,
            options: RecursiveDiffOptions(maxEntries: 3)
        )
        #expect(bothCapped.summary.truncated)
        #expect(bothCapped.summary.truncationReason == "left+right maxEntries (3)")
        #expect(bothCapped.summary.identical == ["notes/f1.txt", "notes/f2.txt"])
        #expect(bothCapped.summary.leftOnly.isEmpty)
        #expect(bothCapped.summary.rightOnly.isEmpty)

        // Asymmetric: only left exceeds maxEntries (3); right has only notes + f1.txt (2).
        for i in 2...5 {
            try fm.removeItem(at: dirB.appendingPathComponent("notes/f\(i).txt"))
        }
        let leftCapped = DirectoryDiffRecursive.compare(
            leftRoot: dirA,
            rightRoot: dirB,
            options: RecursiveDiffOptions(maxEntries: 3)
        )
        #expect(leftCapped.summary.truncated)
        #expect(leftCapped.summary.truncationReason == "left maxEntries (3)")
        #expect(leftCapped.summary.identical == ["notes/f1.txt"])
        #expect(leftCapped.summary.leftOnly == ["notes/f2.txt"])
        #expect(leftCapped.summary.rightOnly.isEmpty)
    }

    @Test("CLI parses diff -r / --recursive before and after paths and outputs recursive JSON")
    func cliRecursiveDiffParsingAndJSON() throws {
        #expect(try FmgrCLICommand.parse(arguments: ["diff", "-r", "/tmp/a", "/tmp/b"]) == .diff(leftPath: "/tmp/a", rightPath: "/tmp/b", recursive: true, json: false))
        #expect(try FmgrCLICommand.parse(arguments: ["diff", "/tmp/a", "/tmp/b", "--recursive", "--json"]) == .diff(leftPath: "/tmp/a", rightPath: "/tmp/b", recursive: true, json: true))
        #expect(try FmgrCLICommand.parse(arguments: ["diff", "--json", "/tmp/a", "-r", "/tmp/b"]) == .diff(leftPath: "/tmp/a", rightPath: "/tmp/b", recursive: true, json: true))

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-rdiff-cli-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        try fm.createDirectory(at: dirA.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB.appendingPathComponent("sub"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try Data("a".utf8).write(to: dirA.appendingPathComponent("sub/only.txt"))
        let env = FmgrCLIEnvironment(store: SessionStore(fileURL: root.appendingPathComponent("session.json")), currentDirectory: root.path)
        let jsonOut = FmgrCLIRunner.run(arguments: ["diff", "-r", dirA.path, dirB.path, "--json"], env: env)
        #expect(jsonOut.exitCode == 0)
        let decoded = try JSONDecoder().decode(RecursiveDiffSummary.self, from: Data(jsonOut.stdout.utf8))
        #expect(decoded.leftOnly == ["sub/only.txt"])
        #expect(!decoded.truncated)
    }

    @Test("dataless folder is skipped without reporting the other side's contents as one-sided")
    func datalessFolderIsNotDescended() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-rdiff-cloud-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        for dir in [dirA, dirB] {
            try fm.createDirectory(at: dir.appendingPathComponent("cloud"), withIntermediateDirectories: true)
        }
        try Data("x".utf8).write(to: dirA.appendingPathComponent("cloud/hidden.txt"))
        try Data("y".utf8).write(to: dirB.appendingPathComponent("cloud/local.txt"))

        let result = DirectoryDiffRecursive.compare(leftRoot: dirA, rightRoot: dirB, isDataless: { $0.hasSuffix("/A/cloud") })
        #expect(result.summary.skippedCloudCount == 1)
        #expect(result.summary.leftOnly.isEmpty)
        #expect(result.summary.rightOnly.isEmpty)
        #expect(result.leftTopLevelBadges["cloud"] == nil)
        #expect(result.rightTopLevelBadges["cloud"] == nil)
    }
}
