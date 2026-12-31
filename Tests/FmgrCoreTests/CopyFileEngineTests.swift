import Foundation
import os
import Testing
@testable import FmgrCore

/// Uses the cross-volume path inside one temporary folder.
struct CopyFileEngineTests {
    @Test func copiesTreeWithNamesTagsLinksAndDates() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let tree = try disk.makeTree()
        let old = Date(timeIntervalSince1970: 1_600_000_000)
        let nested = tree.appendingPathComponent("하위 폴더", isDirectory: true)
        try FinderTags.write([FinderTag(name: "검토", color: .red)], path: nested.appendingPathComponent("보고서.txt").path)
        for folder in [nested, tree] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: folder.path)
        }

        let copy = try disk.engine.copyItem(at: tree, toDirectory: disk.dst)
        let copied = copy.appendingPathComponent("하위 폴더", isDirectory: true)
        #expect(try Data(contentsOf: copied.appendingPathComponent("보고서.txt")) == Data("본문".utf8))
        #expect(FinderTags.read(path: copied.appendingPathComponent("보고서.txt").path) == [FinderTag(name: "검토", color: .red)])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: copy.appendingPathComponent("loop").path) == ".")
        #expect(try disk.modified(copy) == old)
        #expect(try disk.modified(copied) == old)
        #expect(try disk.names(in: disk.dst) == ["tree"])
    }

    @Test func reportsIncreasingBytesUpToTheFullSize() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let file = try disk.makeFile("big.bin", megabytes: 8)
        let reports = OSAllocatedUnfairLock(initialState: [Int64]())
        let control = TransferControl(onBytes: { copied, total in
            reports.withLock { $0.append(copied) }
            #expect(total == 8 << 20)
        })
        _ = try disk.engine.copyItem(at: file, toDirectory: disk.dst, control: control)
        let bytes = reports.withLock { $0 }
        #expect(bytes.count >= 2)
        #expect(zip(bytes, bytes.dropFirst()).allSatisfy(<))
        #expect(bytes.last == 8 << 20)
    }

    @Test(arguments: [true, false])
    func cancellingInsideAFileLeavesNothingBehind(isMove: Bool) throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let folder = disk.src.appendingPathComponent("many", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        for index in 1...4 { _ = try disk.makeFile("many/\(index).bin", megabytes: 4) }

        let state = OSAllocatedUnfairLock(initialState: (stop: false, reports: [Int64]()))
        let control = TransferControl(
            isCancelled: { state.withLock { $0.stop } },
            onBytes: { copied, _ in state.withLock { $0.stop = true; $0.reports.append(copied) } }
        )
        #expect(throws: CopyFileError.cancelled) {
            _ = isMove
                ? try disk.engine.moveItem(at: folder, toDirectory: disk.dst, control: control)
                : try disk.engine.copyItem(at: folder, toDirectory: disk.dst, control: control)
        }
        let reports = state.withLock { $0.reports }
        #expect(reports.count == 1)
        #expect(try #require(reports.first) < 4 << 20, "stopped inside the first file")
        #expect(try disk.names(in: disk.dst).isEmpty)
        #expect(try disk.names(in: folder) == ["1.bin", "2.bin", "3.bin", "4.bin"])
    }

    @Test func runnerKeepsFinishedItemsWhenStoppedInsideALaterOne() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let sources = try ["a.bin", "b.bin", "c.bin"].map { try disk.makeFile($0, megabytes: 4) }
        let stop = OSAllocatedUnfairLock(initialState: false)
        let outcome = FileTransferRunner.moveItems(
            sources,
            toDirectory: disk.dst,
            using: disk.engine,
            isCancelled: { stop.withLock { $0 } },
            progress: { if $0.currentName == "b.bin", $0.copiedBytes != nil { stop.withLock { $0 = true } } }
        )
        #expect(outcome.wasCancelled)
        #expect(outcome.failures.isEmpty)
        #expect(outcome.moveRecords == [FileMoveRecord(from: sources[0], to: disk.dst.appendingPathComponent("a.bin"))])
        #expect(try disk.names(in: disk.dst) == ["a.bin"])
        #expect(try disk.names(in: disk.src) == ["b.bin", "c.bin"])
    }

    @Test(arguments: [true, false])
    func stoppingAReplaceKeepsTheExistingFile(isMove: Bool) throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let source = try disk.makeFile("a.bin", megabytes: 4)
        let existing = disk.dst.appendingPathComponent("a.bin")
        try Data("old".utf8).write(to: existing)
        let stop = OSAllocatedUnfairLock(initialState: false)
        let run = isMove ? FileTransferRunner.moveItems : FileTransferRunner.copyItems
        let outcome = run(
            [source], disk.dst, .replace, disk.engine, LocalReplaceStaging(forcesByteCopy: true),
            { stop.withLock { $0 } },
            { if $0.copiedBytes != nil { stop.withLock { $0 = true } } }
        )
        #expect(outcome.wasCancelled)
        #expect(outcome.replacePlacements.isEmpty)
        #expect(try Data(contentsOf: existing) == Data("old".utf8))
        #expect(try disk.names(in: disk.dst) == ["a.bin"])
        #expect(try disk.names(in: disk.src) == ["a.bin"])
    }

    @Test(arguments: [true, false])
    func anUnreadableFileFailsTheWholeItem(isMove: Bool) throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let tree = try disk.makeTree()
        let secret = tree.appendingPathComponent("a.txt")
        #expect(chmod(secret.path, 0) == 0)
        #expect(throws: CopyFileError.self) {
            _ = isMove
                ? try disk.engine.moveItem(at: tree, toDirectory: disk.dst)
                : try disk.engine.copyItem(at: tree, toDirectory: disk.dst)
        }
        #expect(try disk.names(in: disk.dst).isEmpty)
        #expect(try disk.names(in: tree) == ["a.txt", "loop", "하위 폴더"])
    }

    @Test func moveRemovesTheSourceAfterCopying() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let tree = try disk.makeTree()
        let link = disk.src.appendingPathComponent("broken")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "missing")
        for item in [tree, link] { _ = try disk.engine.moveItem(at: item, toDirectory: disk.dst) }
        #expect(try disk.names(in: disk.dst) == ["broken", "tree"])
        #expect(try disk.names(in: disk.src).isEmpty)
    }

    /// `COPYFILE_RECURSIVE` fails here, because it adds links after making the folder read-only.
    @Test func readOnlyFolderWithALinkIsCopied() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let tree = try disk.makeTree()
        #expect(chmod(tree.path, 0o555) == 0)
        let copy = try disk.engine.copyItem(at: tree, toDirectory: disk.dst)
        #expect(try disk.names(in: copy) == ["a.txt", "loop", "하위 폴더"])
        #expect(access(copy.path, W_OK) != 0)
    }

    @Test func undeletableItemIsNotMoved() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let tree = try disk.makeTree()
        let nested = tree.appendingPathComponent("하위 폴더", isDirectory: true)
        let entry = "!#acl 1\ngroup:ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C:everyone:12:deny:delete\n"
        let acl = try #require(acl_from_text(entry))
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        #expect(acl_set_link_np(nested.path, ACL_TYPE_EXTENDED, acl) == 0)
        #expect(throws: CopyFileError.self) { try disk.engine.moveItem(at: tree, toDirectory: disk.dst) }
        #expect(try disk.names(in: disk.dst).isEmpty)
        #expect(try disk.names(in: tree) == ["a.txt", "loop", "하위 폴더"])

        // The rule is copied too, which would block the copy's final rename.
        _ = try disk.engine.copyItem(at: nested, toDirectory: disk.dst)
        #expect(try disk.names(in: disk.dst) == ["하위 폴더"])
    }

    @Test func lockedItemsCopyButAreNeverHalfMoved() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let tree = try disk.makeTree()
        let locked = tree.appendingPathComponent("a.txt")
        #expect(lchflags(locked.path, UInt32(UF_IMMUTABLE)) == 0)
        #expect(throws: CopyFileError.locked(name: "a.txt")) { try disk.engine.moveItem(at: tree, toDirectory: disk.dst) }
        #expect(try disk.names(in: disk.dst).isEmpty)
        #expect(try disk.names(in: tree) == ["a.txt", "loop", "하위 폴더"])

        // The copy is locked too, which would block its final rename.
        let copy = try disk.engine.copyItem(at: locked, toDirectory: disk.dst)
        var info = stat()
        #expect(lstat(copy.path, &info) == 0)
        #expect(info.st_flags & UInt32(UF_IMMUTABLE) != 0)
        #expect(try disk.names(in: disk.dst) == ["a.txt"])
    }

    @Test func oneVolumeKeepsTheCloningPath() throws {
        let disk = try CopyDisk()
        defer { disk.cleanUp() }
        let file = try disk.makeFile("a.bin", megabytes: 2)
        #expect(!CopyFileEngine.isCrossVolume(file, directory: disk.dst))
        #expect(CopyFileEngine.isCrossVolume(file, directory: URL(fileURLWithPath: "/dev")))
        let reports = OSAllocatedUnfairLock(initialState: 0)
        let control = TransferControl(onBytes: { _, _ in reports.withLock { $0 += 1 } })
        _ = try LocalFileSystemEngine().copyItem(at: file, toDirectory: disk.dst, control: control)
        #expect(reports.withLock { $0 } == 0)
        #expect(try disk.names(in: disk.dst) == ["a.bin"])
    }

    @Test func statusTextShowsBytesOnlyWhenKnown() {
        let plain = TransferProgress(completed: 1, total: 5, currentName: "a")
        #expect(plain.statusText(verb: "Copying") == "Copying 2 of 5…")
        let bytes = TransferProgress(completed: 1, total: 5, currentName: "a", copiedBytes: 148_000_000, totalBytes: 512_000_000)
        #expect(bytes.statusText(verb: "Copying") == "Copying 2 of 5 — 148 MB / 512 MB…")
    }
}

private struct CopyDisk {
    let root: URL
    let src: URL
    let dst: URL
    let engine = LocalFileSystemEngine(forcesByteCopy: true)

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-copyfile-\(UUID().uuidString)", isDirectory: true)
        src = root.appendingPathComponent("src", isDirectory: true)
        dst = root.appendingPathComponent("dst", isDirectory: true)
        for folder in [src, dst] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    }

    func cleanUp() { ArchiveSafety.removeTree(root) }

    func makeFile(_ name: String, megabytes: Int) throws -> URL {
        let url = src.appendingPathComponent(name)
        try Data(repeating: 7, count: megabytes << 20).write(to: url)
        return url
    }

    /// `tree/` holds a file, a link to itself, and a folder with a Korean name.
    func makeTree() throws -> URL {
        let tree = src.appendingPathComponent("tree", isDirectory: true)
        let nested = tree.appendingPathComponent("하위 폴더", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: tree.appendingPathComponent("a.txt"))
        try Data("본문".utf8).write(to: nested.appendingPathComponent("보고서.txt"))
        try FileManager.default.createSymbolicLink(atPath: tree.appendingPathComponent("loop").path, withDestinationPath: ".")
        return tree
    }

    func names(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).map(\.precomposedStringWithCanonicalMapping).sorted()
    }

    func modified(_ url: URL) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }
}
