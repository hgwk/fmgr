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
}
