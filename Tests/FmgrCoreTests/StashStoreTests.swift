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

    @Test("names that look like zip options are archived as files and never delete sources")
    func createZipTreatsDashNamesAsFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-zip-dash-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let inner = folder.appendingPathComponent("inner.txt")
        let dashM = root.appendingPathComponent("-m")
        let draft = root.appendingPathComponent("-draft.txt")
        for file in [inner, dashM, draft] { try Data("keep".utf8).write(to: file) }

        let moveZip = root.appendingPathComponent("Move.zip")
        try StashState.createZip(from: [dashM.path, folder.path], to: moveZip)
        #expect(try String(contentsOf: inner, encoding: .utf8) == "keep")
        #expect(fm.fileExists(atPath: dashM.path))
        #expect(try zipEntryNames(moveZip) == ["-m", "folder/", "folder/inner.txt"])

        let draftZip = root.appendingPathComponent("Draft.zip")
        try StashState.createZip(from: [draft.path], to: draftZip)
        #expect(try zipEntryNames(draftZip) == ["-draft.txt"])
    }

    @Test("createZip reports noExistingItems without creating an archive")
    func createZipRejectsMissingItems() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-zip-none-\(UUID().uuidString)")
        let zipURL = root.appendingPathExtension("zip")
        do {
            try StashState.createZip(from: [root.path], to: zipURL)
            Issue.record("Expected noExistingItems")
        } catch StashError.noExistingItems {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(!FileManager.default.fileExists(atPath: zipURL.path))
    }

    @Test("stderr larger than the pipe buffer does not hang")
    func createZipDrainsLargeStderr() throws {
        let fm = FileManager.default
        let (root, folder) = try makeFolder("stderr")
        defer { try? fm.removeItem(at: root) }
        // bsdtar warns about each of these empty unreadable files (about 60 bytes) but still succeeds.
        for idx in 0..<3000 {
            let path = folder.appendingPathComponent("locked-\(idx).txt").path
            try #require(fm.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0]))
        }
        let zipURL = root.appendingPathComponent("Stash.zip")
        try StashState.createZip(from: [folder.path], to: zipURL)
        #expect(try zipEntryNames(zipURL).count == 3001)
    }

    @Test("an unreadable file fails the zip and leaves no partial archive")
    func createZipRemovesPartialArchive() throws {
        let fm = FileManager.default
        let (root, folder) = try makeFolder("partial")
        defer { try? fm.removeItem(at: root) }
        try Data("ok".utf8).write(to: folder.appendingPathComponent("ok.txt"))
        let locked = folder.appendingPathComponent("locked.txt")
        try Data("secret".utf8).write(to: locked)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)

        let zipURL = root.appendingPathComponent("Stash.zip")
        do {
            try StashState.createZip(from: [folder.path], to: zipURL)
            Issue.record("Expected zipFailed")
        } catch let StashError.zipFailed(exitCode, message) {
            #expect(exitCode != 0)
            #expect(message.contains("locked.txt"))
        }
        #expect(!fm.fileExists(atPath: zipURL.path))
        let long = StashError.zipFailed(exitCode: 1, message: String(repeating: "x", count: 5_000))
        #expect((long.errorDescription?.count ?? 0) < 500)
    }

    @Test("links inside a folder are stored as links while stashed links are followed")
    func createZipDoesNotFollowNestedSymlinks() throws {
        let fm = FileManager.default
        let (root, folder) = try makeFolder("links")
        defer { try? fm.removeItem(at: root) }
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("private".utf8).write(to: outside.appendingPathComponent("secret.txt"))
        try Data("a".utf8).write(to: folder.appendingPathComponent("보고서.txt"))
        try fm.createSymbolicLink(atPath: folder.appendingPathComponent("loop").path, withDestinationPath: "..")
        try fm.createSymbolicLink(atPath: folder.appendingPathComponent("out").path, withDestinationPath: outside.path)
        try fm.createSymbolicLink(atPath: folder.appendingPathComponent("rel").path, withDestinationPath: "./보고서.txt")
        let stashedLink = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: stashedLink, withDestinationURL: outside)

        let zipURL = root.appendingPathComponent("Stash.zip")
        try StashState.createZip(from: [folder.path, stashedLink.path], to: zipURL)

        let extracted = root.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extracted, withIntermediateDirectories: true)
        #expect(try run("/usr/bin/ditto", ["-xk", zipURL.path, extracted.path]).status == 0)
        let names = try fm.contentsOfDirectory(atPath: extracted.appendingPathComponent("folder").path)
        #expect(Set(names.map(\.precomposedStringWithCanonicalMapping)) == ["보고서.txt", "loop", "out", "rel"])
        #expect(try fm.destinationOfSymbolicLink(atPath: extracted.appendingPathComponent("folder/loop").path) == "..")
        #expect(try fm.destinationOfSymbolicLink(atPath: extracted.appendingPathComponent("folder/rel").path).hasPrefix("./"))
        #expect(fm.fileExists(atPath: extracted.appendingPathComponent("link/secret.txt").path))
    }

    @Test("createZip never overwrites an existing file")
    func createZipKeepsExistingDestination() throws {
        let fm = FileManager.default
        let (root, folder) = try makeFolder("existing")
        defer { try? fm.removeItem(at: root) }
        let zipURL = root.appendingPathComponent("Stash.zip")
        try Data("mine".utf8).write(to: zipURL)
        #expect(throws: CocoaError.self) { try StashState.createZip(from: [folder.path], to: zipURL) }
        #expect(try Data(contentsOf: zipURL) == Data("mine".utf8))
    }

    private func makeFolder(_ label: String) throws -> (root: URL, folder: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-zip-\(label)-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (root, folder)
    }

    private func zipEntryNames(_ url: URL) throws -> [String] {
        try run("/usr/bin/unzip", ["-Z1", url.path]).output.split(separator: "\n").map(String.init).sorted()
    }

    private func run(_ executable: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
