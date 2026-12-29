import Foundation
import Testing
@testable import FmgrCore

@Suite("DirectorySync")
struct DirectorySyncTests {
    @Test("planSync selects onlyHere/newerHere files, skips identical/older/dirs/cloudOnly, and disambiguates archive URLs")
    func plansSyncSafely() {
        let srcDir = URL(fileURLWithPath: "/Users/demo/src")
        let dstDir = URL(fileURLWithPath: "/Users/demo/dst")
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        let srcEntries = [
            FileEntry(url: srcDir.appendingPathComponent("new.txt"), name: "new.txt", isDirectory: false),
            FileEntry(url: srcDir.appendingPathComponent("updated.md"), name: "updated.md", isDirectory: false),
            FileEntry(url: srcDir.appendingPathComponent("same.txt"), name: "same.txt", isDirectory: false),
            FileEntry(url: srcDir.appendingPathComponent("old.txt"), name: "old.txt", isDirectory: false),
            FileEntry(url: srcDir.appendingPathComponent("subfolder"), name: "subfolder", isDirectory: true),
            FileEntry(url: srcDir.appendingPathComponent("cloud.pdf"), name: "cloud.pdf", isDirectory: false, cloudStatus: .cloudOnly),
        ]
        let dstEntries = [
            FileEntry(url: dstDir.appendingPathComponent("updated.md"), name: "updated.md", isDirectory: false),
        ]
        let badges: [String: DiffBadge] = [
            "new.txt": .onlyHere,
            "updated.md": .newerHere,
            "same.txt": .identical,
            "old.txt": .olderHere,
            "subfolder": .onlyHere,
            "cloud.pdf": .onlyHere,
        ]

        let plan = DirectorySync.planSync(
            from: srcEntries, sourceDir: srcDir,
            to: dstEntries, destDir: dstDir,
            badges: badges, now: now,
            exists: { $0.lastPathComponent.hasPrefix("updated_") && !$0.lastPathComponent.contains("copy") }
        )
        #expect(plan.copyNewCount == 1)
        #expect(plan.updateCount == 1)
        #expect(plan.skippedDirectories == ["subfolder"])
        #expect(plan.skippedCloudOnly == ["cloud.pdf"])
        #expect(plan.operations[0].kind == .copyNew)
        #expect(plan.operations[0].archiveURL == nil)
        #expect(plan.operations[1].kind == .updateExisting)
        #expect(plan.operations[1].archiveURL?.deletingLastPathComponent().lastPathComponent == "Previous Versions")
        #expect(plan.operations[1].archiveURL?.lastPathComponent.contains("copy.md") == true)
    }

    @Test("execute copies new files, archives overwritten originals, and updates destination")
    func executesSyncWithArchive() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-sync-\(UUID().uuidString)", isDirectory: true)
        let srcDir = root.appendingPathComponent("left", isDirectory: true)
        let dstDir = root.appendingPathComponent("right", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let newSrc = srcDir.appendingPathComponent("added.txt")
        let updSrc = srcDir.appendingPathComponent("notes.md")
        let updDst = dstDir.appendingPathComponent("notes.md")
        try Data("new payload".utf8).write(to: newSrc)
        try Data("version 2".utf8).write(to: updSrc)
        try Data("version 1".utf8).write(to: updDst)

        let srcEntries = [
            FileEntry(url: newSrc, name: "added.txt", isDirectory: false),
            FileEntry(url: updSrc, name: "notes.md", isDirectory: false),
        ]
        let dstEntries = [
            FileEntry(url: updDst, name: "notes.md", isDirectory: false),
        ]
        let badges: [String: DiffBadge] = ["added.txt": .onlyHere, "notes.md": .newerHere]
        let plan = DirectorySync.planSync(from: srcEntries, sourceDir: srcDir, to: dstEntries, destDir: dstDir, badges: badges)

        let outcome = try DirectorySync.execute(plan)
        #expect(outcome.copied == 1)
        #expect(outcome.updated == 1)
        #expect(outcome.archived == 1)
        #expect(try String(contentsOf: dstDir.appendingPathComponent("added.txt"), encoding: .utf8) == "new payload")
        #expect(try String(contentsOf: updDst, encoding: .utf8) == "version 2")
        let archive = try #require(plan.operations.first(where: { $0.kind == .updateExisting })?.archiveURL)
        #expect(try String(contentsOf: archive, encoding: .utf8) == "version 1")
    }

    @Test("a failed copy keeps the existing target and reports what finished before it")
    func failedCopyLeavesTargetUntouched() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let first = try f.addUpdate("a.txt")
        let second = try f.addUpdate("b.txt")
        try f.fm.removeItem(at: second.sourceURL)

        let error = #expect(throws: SyncExecutionError.self) {
            _ = try DirectorySync.execute(SyncPlan(operations: [first, second]))
        }
        #expect(error?.copied == 0)
        #expect(error?.updated == 1)
        #expect(error?.archived == 1)
        #expect(error?.failedName == "b.txt")
        #expect(try f.text(first.destinationURL) == "new a.txt")
        #expect(try f.text(second.destinationURL) == "old b.txt")
        let archive = try #require(second.archiveURL)
        #expect(!f.fm.fileExists(atPath: archive.path))
        #expect(try f.stagedLeftovers().isEmpty)
    }

    @Test("a new file never replaces one that appeared after planning")
    func copyNewKeepsUnexpectedTarget() throws {
        let f = try Fixture(); defer { f.cleanup() }
        let source = f.src.appendingPathComponent("new.txt")
        let target = f.dst.appendingPathComponent("new.txt")
        try Data("mine".utf8).write(to: source)
        try Data("theirs".utf8).write(to: target)

        #expect(throws: SyncExecutionError.self) {
            _ = try DirectorySync.execute(SyncPlan(operations: [SyncOperation(sourceURL: source, destinationURL: target, kind: .copyNew)]))
        }
        #expect(try f.text(target) == "theirs")
        #expect(try f.stagedLeftovers().isEmpty)
    }

    @Test("if the staged copy cannot be put in place, the archived original is restored")
    func failedSwapRestoresOriginal() throws {
        final class StagedMoveFails: FileManager {
            override func moveItem(at srcURL: URL, to dstURL: URL) throws {
                if srcURL.lastPathComponent.hasPrefix(DirectorySync.stagingPrefix) { throw CocoaError(.fileWriteUnknown) }
                try super.moveItem(at: srcURL, to: dstURL)
            }
        }
        let f = try Fixture(); defer { f.cleanup() }
        let op = try f.addUpdate("a.txt")

        #expect(throws: SyncExecutionError.self) {
            _ = try DirectorySync.execute(SyncPlan(operations: [op]), using: StagedMoveFails())
        }
        #expect(try f.text(op.destinationURL) == "old a.txt")
        let archive = try #require(op.archiveURL)
        #expect(!f.fm.fileExists(atPath: archive.path))
        #expect(try f.stagedLeftovers().isEmpty)
    }

    @Test("a locked source file syncs and stays locked")
    func lockedSourceSyncs() throws {
        let f = try Fixture()
        let op = try f.addUpdate("a.txt")
        defer {
            for url in [op.sourceURL, op.destinationURL] { try? f.fm.setAttributes([.immutable: false], ofItemAtPath: url.path) }
            f.cleanup()
        }
        try f.fm.setAttributes([.immutable: true], ofItemAtPath: op.sourceURL.path)

        #expect(try DirectorySync.execute(SyncPlan(operations: [op])).updated == 1)
        #expect(try f.text(op.destinationURL) == "new a.txt")
        #expect(try f.fm.attributesOfItem(atPath: op.destinationURL.path)[.immutable] as? Bool == true)
        #expect(try f.stagedLeftovers().isEmpty)
    }

    private struct Fixture {
        let fm = FileManager.default
        let root: URL
        let src: URL
        let dst: URL

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-sync-\(UUID().uuidString)", isDirectory: true)
            src = root.appendingPathComponent("left", isDirectory: true)
            dst = root.appendingPathComponent("right", isDirectory: true)
            for dir in [src, dst] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        }

        func cleanup() { try? fm.removeItem(at: root) }
        func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

        func addUpdate(_ name: String) throws -> SyncOperation {
            let source = src.appendingPathComponent(name)
            let target = dst.appendingPathComponent(name)
            try Data("new \(name)".utf8).write(to: source)
            try Data("old \(name)".utf8).write(to: target)
            let archive = dst.appendingPathComponent(DirectorySync.archiveFolderName).appendingPathComponent(name)
            return SyncOperation(sourceURL: source, destinationURL: target, archiveURL: archive, kind: .updateExisting)
        }

        func stagedLeftovers() throws -> [String] {
            try fm.contentsOfDirectory(atPath: dst.path).filter { $0.hasPrefix(DirectorySync.stagingPrefix) }
        }
    }
}
