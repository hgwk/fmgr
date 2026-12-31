import Darwin
import Foundation
import Testing
@testable import FmgrCore

@Suite("Extract Here safety checks")
struct ArchiveSafetyTests {
    private func expectRejected(
        _ entries: [ArchiveFixture.Entry],
        limits: ArchiveLimits = ArchiveLimits(),
        _ expected: ArchiveError
    ) throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let tar = try box.tar("bad.tar", entries)
        #expect(throws: expected) { try ArchiveService.extract(archive: tar, in: box.root, limits: limits) }
        #expect(try box.names() == ["bad.tar"])
    }

    @Test("paths outside the destination are rejected", arguments: [
        "../escape.txt", "a/../../escape.txt", "./../escape.txt", "/tmp/escape.txt", "a/..",
    ])
    func rejectsUnsafePaths(name: String) throws {
        try expectRejected([.init(name: "ok.txt"), .init(name: name)], .unsafePath(name))
    }

    @Test("an owner name cannot hide an unsafe path")
    func rejectsSpoofedColumns() throws {
        try expectRejected([.init(name: "../escape.txt", owner: "a b 7 Jan 1 2020 ok.txt")], .unsafePath("../escape.txt"))
    }

    @Test("links, devices, and FIFOs are rejected", arguments: ["1", "2", "3", "4", "6"] as [Character])
    func rejectsSpecialEntries(type: Character) throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let tar = try box.tar("bad.tar", [.init(name: "ok.txt"), .init(name: "special", type: type, link: "ok.txt")])
        do {
            _ = try ArchiveService.extract(archive: tar, in: box.root)
            Issue.record("Expected linkOrSpecialFile")
        } catch let ArchiveError.linkOrSpecialFile(name) {
            #expect(name.hasPrefix("special"))
        }
        #expect(try box.names() == ["bad.tar"])
    }

    @Test("a symlink inside a zip is rejected")
    func rejectsZipSymlink() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        try box.write("folder/a.txt")
        try FileManager.default.createSymbolicLink(atPath: box.url("folder/link").path, withDestinationPath: "/etc")
        let zip = try ArchiveService.compress(items: [box.url("folder")], in: box.root)
        #expect(throws: ArchiveError.self) { try ArchiveService.extract(archive: zip, in: box.root) }
        #expect(try box.names() == ["folder", "folder.zip"])
    }

    @Test("entry count and declared size are capped")
    func enforcesLimits() throws {
        var limits = ArchiveLimits()
        limits.maxEntries = 2
        try expectRejected([.init(name: "a"), .init(name: "b"), .init(name: "c")], limits: limits, .tooManyEntries(limit: 2))
        try expectRejected((0..<200).map { .init(name: "\($0)-" + String(repeating: "n", count: 90)) }, limits: limits, .tooManyEntries(limit: 2))
        limits = ArchiveLimits()
        limits.maxBytes = 7
        try expectRejected([.init(name: "a"), .init(name: "b")], limits: limits, .tooLarge(limitBytes: 7))
    }

    @Test("files larger than the limit on disk are noticed")
    func measuresActualSize() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        try box.write("d/big", String(repeating: "x", count: 20_000))
        var limits = ArchiveLimits()
        #expect(!ArchiveSafety.exceedsLimits(box.root, limits: limits))
        limits.maxBytes = 1_000
        #expect(ArchiveSafety.exceedsLimits(box.root, limits: limits))
    }

    @Test("empty, disguised, and damaged archives are rejected without leftovers")
    func rejectsUnusableArchives() throws {
        try expectRejected([], .empty("bad.tar"))
        try expectRejected([.init(name: "__MACOSX/a.txt")], .empty("bad.tar"))
        let box = try ArchiveFixture(); defer { box.remove() }
        let disguised = try box.write("fake.zip", "#mtree\n./a.txt type=file size=1 contents=/tmp/demo.txt\n")
        #expect(throws: ArchiveError.unsupportedFormat("fake.zip")) { try ArchiveService.extract(archive: disguised, in: box.root) }
        try box.write("payload.txt", String(repeating: "payload ", count: 400))
        let zip = try ArchiveService.compress(items: [box.url("payload.txt")], in: box.root)
        try Data(contentsOf: zip).prefix(60).write(to: zip)
        #expect(throws: ArchiveError.self) { try ArchiveService.extract(archive: zip, in: box.root) }
        #expect(try box.names() == ["fake.zip", "payload.txt", "payload.zip"])
    }

    @Test("names that are not UTF-8 give a clear error")
    func rejectsForeignEncoding() throws {
        let line = Data("-rw-r--r--  0 0      0           2 Jan  1  1970 ".utf8) + Data([0xC7, 0xD1, 0x0A])
        #expect(throws: ArchiveError.unreadableNames) {
            try ArchiveSafety.checkListing(line + Data("Archive Format: ZIP 2.0\n".utf8), archiveName: "a.zip", limits: ArchiveLimits())
        }
    }

    @Test("password failures are reported as unsupported")
    func reportsEncryption() {
        #expect(ArchiveSafety.failure("a.txt: Incorrect passphrase: Unknown error: -1") == .encrypted)
    }

    @Test("quarantine reaches every file and folder, including read-only ones")
    func propagatesQuarantine() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let tar = try box.tar("web.tar", [
            .init(name: "app/", type: "5", mode: 0o755), .init(name: "app/run.sh", mode: 0o755),
            .init(name: "app/locked/", type: "5", mode: 0o755), .init(name: "app/locked/r.txt", mode: 0o444),
            .init(name: "app/sealed/", type: "5", mode: 0),
        ])
        let clean = try ArchiveService.extract(archive: tar, in: box.root)
        #expect(ArchiveFixture.quarantine(on: clean.appendingPathComponent("run.sh")) == nil)
        let value = "0081;00000000;Example;"
        try #require(ArchiveFixture.setQuarantine(value, on: tar))
        let app = try ArchiveService.extract(archive: tar, in: box.root)
        for path in ["", "run.sh", "locked", "locked/r.txt", "sealed"] {
            #expect(ArchiveFixture.quarantine(on: app.appendingPathComponent(path)) == value, "\(path)")
        }
        let mode = try FileManager.default.attributesOfItem(atPath: app.appendingPathComponent("locked/r.txt").path)[.posixPermissions]
        #expect(mode as? Int == 0o444)
    }

    @Test("Finder metadata survives, but an archived ACL cannot block deletion")
    func keepsMetadataWithoutACL() throws {
        let box = try ArchiveFixture(); defer { box.remove() }
        let file = try box.write("src/a.txt")
        try #require(setxattr(file.path, "user.tag", "v", 1, 0, 0) == 0)
        for rule in [["+a", "everyone deny delete"], ["-N"]] {
            if rule == ["-N"] { try box.bsdtar(["-czf", "m.tgz", "src"]) }
            let chmod = Process()
            chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
            chmod.arguments = rule + [file.path]
            try chmod.run()
            chmod.waitUntilExit()
            try #require(chmod.terminationStatus == 0)
        }
        let made = try ArchiveService.extract(archive: box.url("m.tgz"), in: box.root).appendingPathComponent("a.txt")
        #expect(getxattr(made.path, "user.tag", nil, 0, 0, 0) == 1)
        try FileManager.default.removeItem(at: made)
    }
}
