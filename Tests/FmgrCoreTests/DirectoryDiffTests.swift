import Foundation
import Testing
@testable import FmgrCore

@Suite("DirectoryDiff and CLI diff command")
struct DirectoryDiffTests {
    private func makeEntry(_ url: URL, modifiedAt: Date? = nil) throws -> FileEntry {
        let vals = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        let isDir = vals.isDirectory ?? false
        return FileEntry(
            url: url,
            name: url.lastPathComponent,
            isDirectory: isDir,
            size: isDir ? nil : vals.fileSize.map(Int64.init),
            modifiedAt: modifiedAt ?? vals.contentModificationDate
        )
    }

    @Test("compares identical, hash-differing, size/time-differing, onlyHere, collision, and NFC/NFD names")
    func comparesMixedDirectories() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-diff-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("A", isDirectory: true)
        let dirB = root.appendingPathComponent("B", isDirectory: true)
        try fm.createDirectory(at: dirA, withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let tOld = Date(timeIntervalSince1970: 1_700_000_000)
        let tNew = tOld.addingTimeInterval(60)

        try Data("same".utf8).write(to: dirA.appendingPathComponent("same.txt"))
        try Data("same".utf8).write(to: dirB.appendingPathComponent("same.txt"))

        try Data("aaaa".utf8).write(to: dirA.appendingPathComponent("hash.txt"))
        try Data("bbbb".utf8).write(to: dirB.appendingPathComponent("hash.txt"))

        try Data("short".utf8).write(to: dirA.appendingPathComponent("size.txt"))
        try Data("much longer".utf8).write(to: dirB.appendingPathComponent("size.txt"))

        try Data("onlyL".utf8).write(to: dirA.appendingPathComponent("left.txt"))
        try Data("onlyR".utf8).write(to: dirB.appendingPathComponent("right.txt"))

        try Data("file".utf8).write(to: dirA.appendingPathComponent("clash"))
        try fm.createDirectory(at: dirB.appendingPathComponent("clash"), withIntermediateDirectories: true)

        let nfcName = "메모.txt".precomposedStringWithCanonicalMapping
        let nfdName = "메모.txt".decomposedStringWithCanonicalMapping
        try Data("ko".utf8).write(to: dirA.appendingPathComponent(nfcName))
        try Data("ko".utf8).write(to: dirB.appendingPathComponent(nfdName))

        let leftEntries = [
            try makeEntry(dirA.appendingPathComponent("same.txt"), modifiedAt: tOld),
            try makeEntry(dirA.appendingPathComponent("hash.txt"), modifiedAt: tOld),
            try makeEntry(dirA.appendingPathComponent("size.txt"), modifiedAt: tNew),
            try makeEntry(dirA.appendingPathComponent("left.txt"), modifiedAt: tOld),
            try makeEntry(dirA.appendingPathComponent("clash"), modifiedAt: tOld),
            try makeEntry(dirA.appendingPathComponent(nfcName), modifiedAt: tOld),
        ]
        let rightEntries = [
            try makeEntry(dirB.appendingPathComponent("same.txt"), modifiedAt: tOld),
            try makeEntry(dirB.appendingPathComponent("hash.txt"), modifiedAt: tOld),
            try makeEntry(dirB.appendingPathComponent("size.txt"), modifiedAt: tOld),
            try makeEntry(dirB.appendingPathComponent("right.txt"), modifiedAt: tOld),
            try makeEntry(dirB.appendingPathComponent("clash"), modifiedAt: tOld),
            try makeEntry(dirB.appendingPathComponent(nfdName), modifiedAt: tOld),
        ]

        let hashed = DirectoryDiff.compare(left: leftEntries, right: rightEntries, hashFiles: true)
        #expect(hashed.leftBadges["same.txt"] == .identical)
        #expect(hashed.leftBadges["hash.txt"] == .different)
        #expect(hashed.rightBadges["hash.txt"] == .different)
        #expect(hashed.leftBadges["size.txt"] == .newerHere)
        #expect(hashed.rightBadges["size.txt"] == .olderHere)
        #expect(hashed.leftBadges["left.txt"] == .onlyHere)
        #expect(hashed.rightBadges["right.txt"] == .onlyHere)
        #expect(hashed.leftBadges["clash"] == .different)
        #expect(hashed.leftBadges[DirectoryDiff.canonicalKey(nfcName)] == .identical)
        #expect(hashed.summary.identicalCount == 2)
        #expect(hashed.summary.leftNewer == ["size.txt"])
        #expect(hashed.summary.leftOnly == ["left.txt"])
        #expect(hashed.summary.rightOnly == ["right.txt"])

        let unhashed = DirectoryDiff.compare(left: leftEntries, right: rightEntries, hashFiles: false)
        #expect(unhashed.leftBadges["hash.txt"] == .identical)
    }

    @Test("CLI parser parses diff command and rejects invalid args; legacy RemoteCommand decodes")
    func cliAndRemoteCommand() throws {
        #expect(try FmgrCLICommand.parse(arguments: ["diff", "/tmp/a", "/tmp/b"]) == .diff(leftPath: "/tmp/a", rightPath: "/tmp/b", recursive: false, json: false))
        #expect(try FmgrCLICommand.parse(arguments: ["diff", "/tmp/a", "/tmp/b", "--json"]) == .diff(leftPath: "/tmp/a", rightPath: "/tmp/b", recursive: false, json: true))
        #expect(throws: FmgrCLIError.self) {
            _ = try FmgrCLICommand.parse(arguments: ["diff", "/tmp/onlyOne"])
        }
        #expect(throws: FmgrCLIError.self) {
            _ = try FmgrCLICommand.parse(arguments: ["diff", "/tmp/a", "/tmp/b", "--bogus"])
        }

        let legacy = #"{"action":"open","path":"/tmp/doc","newTab":false,"split":false}"#
        let decoded = try JSONDecoder().decode(RemoteCommand.self, from: Data(legacy.utf8))
        #expect(decoded.secondaryPath == nil)

        let diffCmd = RemoteCommand(action: .diff, path: "/tmp/a", secondaryPath: "/tmp/b")
        let roundTrip = try JSONDecoder().decode(RemoteCommand.self, from: JSONEncoder().encode(diffCmd))
        #expect(roundTrip == diffCmd)
        #expect(roundTrip.descriptionSummary.contains("diff"))
    }
}
