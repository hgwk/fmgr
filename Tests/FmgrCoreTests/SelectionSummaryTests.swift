import Foundation
import Testing
@testable import FmgrCore

struct SelectionSummaryTests {
    @Test func summarizesEntriesCountsAndTotalFileBytes() {
        let dir = FileEntry(url: URL(fileURLWithPath: "/tmp/demo/sub"), name: "sub", isDirectory: true, isPackage: false, isHidden: false, isSymlink: false, size: nil, modifiedAt: nil, kind: "Folder")
        let f1 = FileEntry(url: URL(fileURLWithPath: "/tmp/demo/a.txt"), name: "a.txt", isDirectory: false, isPackage: false, isHidden: false, isSymlink: false, size: 120, modifiedAt: nil, kind: "Text")
        let f2 = FileEntry(url: URL(fileURLWithPath: "/tmp/demo/b.txt"), name: "b.txt", isDirectory: false, isPackage: false, isHidden: false, isSymlink: false, size: 380, modifiedAt: nil, kind: "Text")

        let summary = SelectionSummary.from(entries: [dir, f1, f2])
        #expect(summary.totalCount == 3)
        #expect(summary.fileCount == 2)
        #expect(summary.folderCount == 1)
        #expect(summary.totalFileBytes == 500)
        #expect(summary.parentDirectoryPath == "/tmp/demo")
    }

    @Test func loadsSummaryFromDiskURLs() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-summary-\(UUID().uuidString)")
        let sub = temp.appendingPathComponent("folder")
        let file = temp.appendingPathComponent("note.bin")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 42).write(to: file)
        defer { try? FileManager.default.removeItem(at: temp) }

        let summary = SelectionSummary.load(urls: [sub, file])
        #expect(summary.totalCount == 2)
        #expect(summary.fileCount == 1)
        #expect(summary.folderCount == 1)
        #expect(summary.totalFileBytes == 42)
        #expect(summary.parentDirectoryPath == DirectoryHistory.normalize(temp.path))
    }

    @Test func clearsParentWhenSelectionSpansDirectories() {
        let a = FileEntry(url: URL(fileURLWithPath: "/tmp/one/a.txt"), name: "a.txt", isDirectory: false, isPackage: false, isHidden: false, isSymlink: false, size: 1, modifiedAt: nil, kind: "Text")
        let b = FileEntry(url: URL(fileURLWithPath: "/tmp/two/b.txt"), name: "b.txt", isDirectory: false, isPackage: false, isHidden: false, isSymlink: false, size: 2, modifiedAt: nil, kind: "Text")
        let summary = SelectionSummary.from(entries: [a, b])
        #expect(summary.parentDirectoryPath == nil)
        #expect(summary.totalFileBytes == 3)
    }
}
