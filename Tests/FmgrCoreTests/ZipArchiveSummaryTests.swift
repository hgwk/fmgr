import Foundation
import Testing
@testable import FmgrCore

@Suite("ZipArchiveSummary")
struct ZipArchiveSummaryTests {
    private func runZip(cwd: URL, archive: URL, args: [String]) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = cwd
        proc.arguments = ["-q", "-r", archive.path] + args
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)
    }

    @Test("parseListing filters __MACOSX and .DS_Store, handles UTF-8 Korean, deduplicates, and enforces caps")
    func parseListingRules() {
        let listing = """
        ./docs/
        docs/보고서.md
        docs/notes.txt
        docs/notes.txt
        __MACOSX/
        __MACOSX/docs/._notes.txt
        .DS_Store
        docs/.DS_Store
        assets/icon.png
        assets/banner.jpg
        """
        let summary = ZipArchiveSummary.parseListing(listing, maxScannedLines: 100, maxTopEntries: 3)
        #expect(summary.folderCount == 1)
        #expect(summary.fileCount == 4)
        #expect(summary.topEntries == ["docs/", "docs/보고서.md", "docs/notes.txt"])
        #expect(summary.remainingCount == 2)
        #expect(!summary.truncated)
        #expect(summary.formattedSummary == "4 files · 1 folder")
        #expect(summary.formattedContents.contains("… (+2 more)"))

        let capped = ZipArchiveSummary.parseListing(listing, maxScannedLines: 2, maxTopEntries: 8)
        #expect(capped.truncated)
        #expect(capped.fileCount + capped.folderCount == 2)
        #expect(capped.formattedSummary.contains("(truncated)"))
    }

    @Test("load reads a real nested temp zip and returns nil for corrupt, non-zip, directory, or missing paths")
    func loadEndToEndAndErrors() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-zip-test-\(UUID().uuidString)", isDirectory: true)
        let staging = root.appendingPathComponent("src", isDirectory: true)
        try fm.createDirectory(at: staging.appendingPathComponent("docs"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try Data("hello".utf8).write(to: staging.appendingPathComponent("README.md"))
        try Data("memo".utf8).write(to: staging.appendingPathComponent("docs/notes.txt"))
        try Data("보고서".utf8).write(to: staging.appendingPathComponent("docs/분기보고서.md"))
        try Data("noise".utf8).write(to: staging.appendingPathComponent(".DS_Store"))

        let zipURL = root.appendingPathComponent("bundle.zip")
        try runZip(cwd: staging, archive: zipURL, args: ["README.md", "docs", ".DS_Store"])

        let loaded = ZipArchiveSummary.load(for: zipURL)
        #expect(loaded != nil)
        #expect(loaded?.fileCount == 3)
        #expect(loaded?.folderCount == 1)
        #expect(loaded?.topEntries.contains("README.md") == true)
        #expect(loaded?.topEntries.contains("docs/notes.txt") == true)
        #expect(loaded?.topEntries.contains("docs/분기보고서.md".precomposedStringWithCanonicalMapping) == true)
        #expect(loaded?.topEntries.contains(where: { $0.contains(".DS_Store") }) == false)

        // Corrupt zip, non-zip, directory, and missing path return nil cleanly.
        let corrupt = root.appendingPathComponent("broken.zip")
        try Data("not a zip archive".utf8).write(to: corrupt)
        #expect(ZipArchiveSummary.load(for: corrupt) == nil)

        let fakeExt = root.appendingPathComponent("renamed.docx")
        try fm.copyItem(at: zipURL, to: fakeExt)
        #expect(ZipArchiveSummary.load(for: fakeExt) == nil)
        #expect(ZipArchiveSummary.load(for: staging) == nil)
        #expect(ZipArchiveSummary.load(for: root.appendingPathComponent("missing.zip")) == nil)
    }

    @Test("parseListing handles empty archive cleanly")
    func emptyArchive() {
        let empty = ZipArchiveSummary.parseListing("__MACOSX/\n.DS_Store\n")
        #expect(empty.fileCount == 0 && empty.folderCount == 0)
        #expect(empty.formattedSummary == "Empty archive")
        #expect(empty.formattedContents.isEmpty)
    }
}
