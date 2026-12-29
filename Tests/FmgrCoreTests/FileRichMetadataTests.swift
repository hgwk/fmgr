import Foundation
import os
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

    @Test("cancelling mid-read stops hashing early and leaves content fields nil")
    func cancellationStopsHashing() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-cancel-\(UUID().uuidString).txt")
        // 16 chunks of 64 KB, and small enough that the text preview would also run.
        try Data(repeating: UInt8(ascii: "a"), count: 1024 * 1024).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let fullChecks = OSAllocatedUnfairLock(initialState: 0)
        let full = FileRichMetadata.load(for: file, isCancelled: {
            fullChecks.withLock { $0 += 1 }
            return false
        })
        #expect(full.sha256Prefix == FileRichMetadata.load(for: file).sha256Prefix)
        #expect(full.sha256Prefix != nil)
        #expect(full.textSnippet != nil)
        #expect(fullChecks.withLock { $0 } > 16)

        let checks = OSAllocatedUnfairLock(initialState: 0)
        let cancelled = FileRichMetadata.load(for: file, isCancelled: {
            checks.withLock { count in
                count += 1
                return count >= 4
            }
        })
        #expect(cancelled.sha256Prefix == nil)
        #expect(cancelled.textLineCount == nil)
        #expect(cancelled.textSnippet == nil)
        #expect(checks.withLock { $0 } <= 5)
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
        #expect(GitRepoInspector.parseStatusPorcelain("## main...origin/main\n") == "main · clean")
        #expect(GitRepoInspector.parseStatusPorcelain("## feature/ui\n M a.swift\n?? b.swift\n D c.swift\n") == "feature/ui · 3 changed")
        #expect(GitRepoInspector.parseStatusPorcelain("## HEAD (no branch)\n") == "detached · clean")

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-git-\(UUID().uuidString)", isDirectory: true)
        let repo = root.appendingPathComponent("repo", isDirectory: true)
        let nested = repo.appendingPathComponent("a/b/c", isDirectory: true)
        let outside = root.appendingPathComponent("plain", isDirectory: true)
        try fm.createDirectory(at: repo.appendingPathComponent(".git", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        #expect(GitRepoInspector.findGitRoot(for: nested)?.standardizedFileURL.path == repo.standardizedFileURL.path)
        #expect(GitRepoInspector.findGitRoot(for: outside) == nil)
    }

    @Test("automatic load reads only the branch and never runs commands from the repo's config")
    func automaticLoadRunsNoRepoCommands() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-git-hooks-\(UUID().uuidString)", isDirectory: true)
        let repo = root.appendingPathComponent("repo", isDirectory: true)
        try fm.createDirectory(at: repo, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let file = repo.appendingPathComponent("a.txt")
        try Data("one".utf8).write(to: file)
        try #require(try runGit(["init", "-q", "-b", "topic/ui", repo.path]) == 0)
        try #require(try runGit(["-C", repo.path, "add", "a.txt"]) == 0)
        try #require(try runGit(["-C", repo.path, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "-m", "x"]) == 0)

        let monitorMarker = root.appendingPathComponent("monitor-ran")
        let filterMarker = root.appendingPathComponent("filter-ran")
        let monitor = try writeScript("touch '\(monitorMarker.path)'", to: root.appendingPathComponent("monitor.sh"))
        let filter = try writeScript("touch '\(filterMarker.path)'\ncat", to: root.appendingPathComponent("filter.sh"))
        try #require(try runGit(["-C", repo.path, "config", "core.fsmonitor", monitor]) == 0)
        try #require(try runGit(["-C", repo.path, "config", "filter.probe.clean", filter]) == 0)
        let info = repo.appendingPathComponent(".git/info", isDirectory: true)
        try fm.createDirectory(at: info, withIntermediateDirectories: true)
        try Data("* filter=probe\n".utf8).write(to: info.appendingPathComponent("attributes"))
        // Same size but a new timestamp makes git status re-read the file through the filter.
        try Data("two".utf8).write(to: file)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_900_000_000)], ofItemAtPath: file.path)

        #expect(FileRichMetadata.load(for: file).gitSummary == "topic/ui")
        #expect(FileRichMetadata.load(for: repo, isDirectory: true).gitSummary == "topic/ui")
        #expect(!fm.fileExists(atPath: monitorMarker.path))
        #expect(!fm.fileExists(atPath: filterMarker.path))

        // On request: the count is real and fsmonitor stays off.
        #expect(GitRepoInspector.loadStatus(for: file, timeoutSeconds: 10) == "topic/ui · 1 changed")
        #expect(!fm.fileExists(atPath: monitorMarker.path))

        // Control: a plain git status in this repo does run both commands.
        try? fm.removeItem(at: filterMarker)
        #expect(try runGit(["-C", repo.path, "status", "--porcelain=v1"]) == 0)
        #expect(fm.fileExists(atPath: monitorMarker.path))
        #expect(fm.fileExists(atPath: filterMarker.path))
    }

    @Test("reads branches through worktree .git files and reports detached HEADs")
    func branchFromWorktreeAndDetachedHead() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-worktree-\(UUID().uuidString)", isDirectory: true)
        let gitDir = root.appendingPathComponent("main/.git/worktrees/wt", isDirectory: true)
        let nested = root.appendingPathComponent("wt/src", isDirectory: true)
        for dir in [gitDir, nested] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        defer { try? fm.removeItem(at: root) }
        let dotGit = root.appendingPathComponent("wt/.git")
        let head = gitDir.appendingPathComponent("HEAD")

        try Data("ref: refs/heads/feature/x\n".utf8).write(to: head)
        try Data("gitdir: ../main/.git/worktrees/wt\n".utf8).write(to: dotGit)
        #expect(GitRepoInspector.readBranchOnly(for: nested) == "feature/x")
        try Data("gitdir: \(gitDir.path)\n".utf8).write(to: dotGit)
        #expect(GitRepoInspector.readBranchOnly(for: nested) == "feature/x")

        try Data("0123456789abcdef0123456789abcdef01234567\n".utf8).write(to: head)
        #expect(GitRepoInspector.readBranchOnly(for: nested) == "detached @ 0123456")
        for invalid in ["", "garbage\n", "ref: refs/heads/.invalid\n"] {
            try Data(invalid.utf8).write(to: head)
            #expect(GitRepoInspector.readBranchOnly(for: nested) == nil)
        }
        try fm.removeItem(at: head)
        #expect(GitRepoInspector.readBranchOnly(for: nested) == nil)
        try #require(mkfifo(head.path, 0o600) == 0)
        #expect(GitRepoInspector.readBranchOnly(for: nested) == nil)
    }

    private func writeScript(_ body: String, to url: URL) throws -> String {
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    private func runGit(_ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(["GIT_CONFIG_GLOBAL": "/dev/null"]) { _, new in new }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
