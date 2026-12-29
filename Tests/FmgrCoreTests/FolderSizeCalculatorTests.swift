import Foundation
import Testing
@testable import FmgrCore

@Suite("FolderSizeCalculator")
struct FolderSizeCalculatorTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-foldersize-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("calculates exact nested bytes, file count, and folder count")
    func nestedDirectoryTotals() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let sub = root.appendingPathComponent("nested/deep", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data(repeating: 0x41, count: 1200).write(to: root.appendingPathComponent("a.bin"))
        try Data(repeating: 0x42, count: 345).write(to: sub.appendingPathComponent("b.bin"))

        let result = try #require(FolderSizeCalculator.calculate(url: root))
        #expect(result.bytes == 1545)
        #expect(result.fileCount == 2)
        #expect(result.folderCount == 2)
        #expect(result.skippedCloudCount == 0)
        #expect(!result.truncated)
        #expect(result.truncationReason == nil)
        #expect(result.formattedSummary.contains("· 2 files"))
    }

    @Test("empty directory reports zero bytes and zero files")
    func emptyDirectory() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let result = try #require(FolderSizeCalculator.calculate(url: root))
        #expect(result.bytes == 0)
        #expect(result.fileCount == 0)
        #expect(result.folderCount == 0)
        #expect(!result.truncated)
        #expect(result.formattedSummary == "0 bytes · 0 files")
    }

    @Test("symlink pointing to parent never loops or double-counts")
    func symlinkCycleSafety() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let payload = root.appendingPathComponent("data.bin")
        try Data(repeating: 0x07, count: 500).write(to: payload)
        let loopLink = root.appendingPathComponent("loop-to-root")
        try FileManager.default.createSymbolicLink(at: loopLink, withDestinationURL: root)
        let fileLink = root.appendingPathComponent("alias.bin")
        try FileManager.default.createSymbolicLink(at: fileLink, withDestinationURL: payload)

        let result = try #require(FolderSizeCalculator.calculate(url: root))
        #expect(result.bytes == 500)
        #expect(result.fileCount == 1)
        #expect(result.folderCount == 0)
        #expect(!result.truncated)
    }

    @Test("maxEntries cap marks result truncated with reason")
    func maxEntriesTruncation() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        for i in 0..<8 {
            try Data(repeating: 0x01, count: 10).write(to: root.appendingPathComponent("f\(i).dat"))
        }

        let result = try #require(FolderSizeCalculator.calculate(url: root, maxEntries: 3))
        #expect(result.truncated)
        #expect(result.truncationReason == "maxEntries (3)")
        #expect(result.fileCount == 3)
        #expect(result.bytes == 30)
        #expect(result.formattedSummary.hasPrefix("≥ "))
        #expect(result.formattedSummary.contains("3+ entries"))
    }

    @Test("isCancelled returning true stops and returns nil")
    func cancellationReturnsNil() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(repeating: 0x01, count: 64).write(to: root.appendingPathComponent("file.bin"))

        #expect(FolderSizeCalculator.calculate(url: root, isCancelled: { true }) == nil)
    }

    @Test("regular file and missing path return nil")
    func nonDirectoryAndMissingReturnNil() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }

        let file = root.appendingPathComponent("single.txt")
        try Data("hello".utf8).write(to: file)
        let missing = root.appendingPathComponent("does-not-exist")

        #expect(FolderSizeCalculator.calculate(url: file) == nil)
        #expect(FolderSizeCalculator.calculate(url: missing) == nil)
    }

    @Test("dataless folders are counted as cloud and never descended into")
    func datalessFolderIsSkipped() throws {
        let root = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let cloud = root.appendingPathComponent("cloud", isDirectory: true)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        try Data(repeating: 0x01, count: 900).write(to: cloud.appendingPathComponent("remote.bin"))
        try Data(repeating: 0x01, count: 100).write(to: root.appendingPathComponent("local.bin"))

        let result = try #require(FolderSizeCalculator.calculate(url: root, isDataless: { $0.hasSuffix("/cloud") }))
        #expect(result.bytes == 100)
        #expect(result.fileCount == 1)
        #expect(result.skippedCloudCount == 1)

        let cloudRoot = try #require(FolderSizeCalculator.calculate(url: cloud, isDataless: { $0.hasSuffix("/cloud") }))
        #expect(cloudRoot.bytes == 0)
        #expect(cloudRoot.skippedCloudCount == 1)
    }
}
