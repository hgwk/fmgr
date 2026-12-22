import Foundation
import Testing
@testable import FmgrCore

@Suite("StashState and zip archiving")
struct StashStoreTests {
    @Test("add deduplicates NFC/NFD equivalents, preserves order, and reports entries")
    func deduplicatesAndTracksExistence() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-stash-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let dir = root.appendingPathComponent("folder", isDirectory: true)
        let nfcFile = root.appendingPathComponent("보고서.txt".precomposedStringWithCanonicalMapping)
        let nfdPath = root.appendingPathComponent("보고서.txt".decomposedStringWithCanonicalMapping).path
        let missing = root.appendingPathComponent("gone.txt").path
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("hi".utf8).write(to: nfcFile)

        var stash = StashState()
        #expect(stash.add([nfcFile.path, nfdPath, dir.path, missing]) == 3)
        #expect(stash.contains(nfdPath))
        #expect(stash.paths.count == 3)

        let entries = stash.entries()
        #expect(entries[0].exists == true && entries[0].isDirectory == false)
        #expect(entries[1].exists == true && entries[1].isDirectory == true)
        #expect(entries[2].exists == false)

        stash.remove(path: nfdPath)
        #expect(stash.paths.count == 2)
        stash.remove([dir.path])
        #expect(stash.paths == [missing])
        stash.clear()
        #expect(stash.paths.isEmpty)
    }

    @Test("archiveURL avoids collisions with existing zip files")
    func archiveURLAvoidsCollisions() {
        let dir = URL(fileURLWithPath: "/tmp/demo-stash")
        let first = StashState.archiveURL(in: dir, exists: { _ in false })
        #expect(first.lastPathComponent == "Stash.zip")

        let second = StashState.archiveURL(in: dir, exists: { $0.lastPathComponent == "Stash.zip" })
        #expect(second.lastPathComponent != "Stash.zip")
        #expect(second.lastPathComponent.hasPrefix("Stash"))
        #expect(second.pathExtension == "zip")
    }

    @Test("createZip bundles files from separate folders including duplicate basenames")
    func createZipBundlesDuplicateBasenames() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-zip-test-\(UUID().uuidString)", isDirectory: true)
        let dirA = root.appendingPathComponent("a", isDirectory: true)
        let dirB = root.appendingPathComponent("b", isDirectory: true)
        try fm.createDirectory(at: dirA, withIntermediateDirectories: true)
        try fm.createDirectory(at: dirB, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let fileA = dirA.appendingPathComponent("note.txt")
        let fileB = dirB.appendingPathComponent("note.txt")
        let fileC = dirB.appendingPathComponent("extra.md")
        try Data("from A".utf8).write(to: fileA)
        try Data("from B".utf8).write(to: fileB)
        try Data("# extra".utf8).write(to: fileC)

        let zipURL = root.appendingPathComponent("Stash.zip")
        try StashState.createZip(from: [fileA.path, fileB.path, fileC.path, root.appendingPathComponent("missing.txt").path], to: zipURL)
        #expect(fm.fileExists(atPath: zipURL.path))

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-l", zipURL.path]
        let pipe = Pipe()
        proc.standardOutput = pipe
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)

        let listing = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(listing.contains("note.txt"))
        #expect(listing.contains("note copy.txt"))
        #expect(listing.contains("extra.md"))
    }
}
