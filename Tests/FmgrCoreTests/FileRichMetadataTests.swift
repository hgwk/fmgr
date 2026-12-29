import Foundation
import Testing
@testable import FmgrCore

@Suite("FileRichMetadata")
struct FileRichMetadataTests {
    @Test("computes known SHA-256 prefix, markdown heading, line count, and 12-line snippet cap")
    func sha256AndMarkdownPreview() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-rich-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let txt = root.appendingPathComponent("hello.txt")
        try Data("hello\n".utf8).write(to: txt)
        let txtMeta = FileRichMetadata.load(for: txt)
        #expect(txtMeta.sha256Prefix == "5891b5b5")
        #expect(txtMeta.textLineCount == 1)
        #expect(txtMeta.markdownHeading == nil)

        let md = root.appendingPathComponent("notes.md")
        let lines = ["# Title Heading"] + (2...16).map { "line \($0)" }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: md)
        let mdMeta = FileRichMetadata.load(for: md)
        #expect(mdMeta.textLineCount == 16)
        #expect(mdMeta.markdownHeading == "Title Heading")
        let snippetLines = mdMeta.textSnippet?.split(separator: "\n") ?? []
        #expect(snippetLines.count == 12)
        #expect(snippetLines.last == "line 12")
    }

    @Test("non-text binary extension skips snippet and line count while keeping SHA-256")
    func binarySkipsTextPreview() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-bin-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let bin = root.appendingPathComponent("data.bin")
        try Data("hello\n".utf8).write(to: bin)
        let meta = FileRichMetadata.load(for: bin)
        #expect(meta.sha256Prefix == "5891b5b5")
        #expect(meta.textLineCount == nil)
        #expect(meta.textSnippet == nil)
    }

    @Test("detects Office lock files for both full-name and dropFirst(2) conventions")
    func officeLockDetection() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-office-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let docA = root.appendingPathComponent("report.docx")
        let docB = root.appendingPathComponent("budget.xlsx")
        let docC = root.appendingPathComponent("deck.pptx")
        try Data().write(to: docA)
        try Data().write(to: docB)
        try Data().write(to: docC)
        try Data().write(to: root.appendingPathComponent("~$report.docx"))
        try Data().write(to: root.appendingPathComponent("~$dget.xlsx"))

        #expect(FileRichMetadata.isOfficeLocked(for: docA))
        #expect(FileRichMetadata.isOfficeLocked(for: docB))
        #expect(!FileRichMetadata.isOfficeLocked(for: docC))
    }

    @Test("parses git status porcelain and finds git root without external calls")
    func gitHelpers() throws {
        #expect(FileRichMetadata.parseGitStatusPorcelain("## main...origin/main\n") == "main · clean")
        #expect(FileRichMetadata.parseGitStatusPorcelain("## feature/ui\n M a.swift\n?? b.swift\n D c.swift\n") == "feature/ui · 3 changed")
        #expect(FileRichMetadata.parseGitStatusPorcelain("## HEAD (no branch)\n") == "detached · clean")

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-git-\(UUID().uuidString)", isDirectory: true)
        let repo = root.appendingPathComponent("repo", isDirectory: true)
        let nested = repo.appendingPathComponent("a/b/c", isDirectory: true)
        let outside = root.appendingPathComponent("plain", isDirectory: true)
        try fm.createDirectory(at: repo.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        #expect(FileRichMetadata.findGitRoot(for: nested)?.standardizedFileURL.path == repo.standardizedFileURL.path)
        #expect(FileRichMetadata.findGitRoot(for: outside) == nil)
    }

    @Test("git summary never runs a core.fsmonitor command from the repo's own config")
    func gitSummaryIgnoresRepoFsmonitorHook() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-fsmonitor-\(UUID().uuidString)", isDirectory: true)
        let repo = root.appendingPathComponent("repo", isDirectory: true)
        try fm.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let marker = root.appendingPathComponent("marker")
        let hook = root.appendingPathComponent("hook.sh")
        try Data("#!/bin/sh\ntouch \"\(marker.path)\"\n".utf8).write(to: hook)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        try #require(try runGit(["init", "-q", repo.path]) == 0)
        try #require(try runGit(["-C", repo.path, "config", "core.fsmonitor", hook.path]) == 0)
        let file = repo.appendingPathComponent("a.txt")
        try Data("a".utf8).write(to: file)

        // Control: an unprotected git status does run the hook.
        #expect(try runGit(["-C", repo.path, "status", "--porcelain=v1"]) == 0)
        try #require(fm.fileExists(atPath: marker.path))
        try fm.removeItem(at: marker)

        let summary = FileRichMetadata.loadGitSummary(for: file, timeoutSeconds: 10)
        #expect(summary?.hasSuffix("· 1 changed") == true)
        #expect(!fm.fileExists(atPath: marker.path))
    }

    private func runGit(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
