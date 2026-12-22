import Foundation
import Testing
@testable import FmgrCore

@Suite("BatchRenamePlanner")
struct BatchRenamePlannerTests {
    private func entry(_ path: String, isDirectory: Bool = false) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: path), name: (path as NSString).lastPathComponent, isDirectory: isDirectory)
    }

    @Test("literal and regex find/replace plus invalid regex reporting")
    func findReplaceAndInvalidRegex() {
        let dir = URL(fileURLWithPath: "/tmp/br")
        let items = [entry("/tmp/br/draft_01.md"), entry("/tmp/br/draft_02.md")]

        let lit = BatchRenamePlanner.plan(
            entries: items,
            rule: BatchRenameRule(find: "draft", replace: "final"),
            existingNamesInParent: [dir: Set(items.map(\.name))]
        )
        #expect(lit.regexError == nil)
        #expect(lit.rows.map(\.proposedName) == ["final_01.md", "final_02.md"])

        let regex = BatchRenamePlanner.plan(
            entries: items,
            rule: BatchRenameRule(find: "draft_(\\d+)", replace: "doc-$1", useRegex: true),
            existingNamesInParent: [dir: Set(items.map(\.name))]
        )
        #expect(regex.regexError == nil)
        #expect(regex.rows.map(\.proposedName) == ["doc-01.md", "doc-02.md"])

        let bad = BatchRenamePlanner.plan(
            entries: items,
            rule: BatchRenameRule(find: "[unclosed", replace: "x", useRegex: true),
            existingNamesInParent: [dir: Set(items.map(\.name))]
        )
        #expect(bad.regexError != nil)
    }

    @Test("prefix, suffix, sequence padding, and date token preserve extensions and dotfiles")
    func prefixSuffixSequenceAndDate() {
        let dir = URL(fileURLWithPath: "/tmp/br")
        let items = [entry("/tmp/br/report.pdf"), entry("/tmp/br/.gitignore"), entry("/tmp/br/Assets", isDirectory: true)]
        var comps = DateComponents(); comps.year = 2026; comps.month = 12; comps.day = 22
        let date = Calendar(identifier: .gregorian).date(from: comps)!

        let res = BatchRenamePlanner.plan(
            entries: items,
            rule: BatchRenameRule(prefix: "p_", suffix: "_s", sequenceEnabled: true, sequenceStart: 1, sequencePadding: 2, sequencePrefix: "_", prependDate: true),
            existingNamesInParent: [dir: Set(items.map(\.name))],
            date: date
        )
        #expect(res.rows.map(\.proposedName) == [
            "p_20261222_report_s_01.pdf",
            "p_20261222_.gitignore_s_02",
            "p_20261222_Assets_s_03",
        ])
    }

    @Test("version bump preserves zero-padding and skips unversioned stems")
    func versionBump() {
        let dir = URL(fileURLWithPath: "/tmp/br")
        let items = [entry("/tmp/br/report_v01.md"), entry("/tmp/br/deck-v09.pptx"), entry("/tmp/br/notes.md")]
        let res = BatchRenamePlanner.plan(
            entries: items,
            rule: BatchRenameRule(bumpVersion: true),
            existingNamesInParent: [dir: Set(items.map(\.name))]
        )
        #expect(res.rows.map(\.proposedName) == ["report_v02.md", "deck-v10.pptx", "notes.md"])
        #expect(res.rows[2].isChanged == false)
    }

    @Test("collision detection flags duplicates and untouched siblings while allowing chains and swaps")
    func collisionDetection() {
        let dir = URL(fileURLWithPath: "/tmp/br")
        let dup = BatchRenamePlanner.plan(
            entries: [entry("/tmp/br/a.txt"), entry("/tmp/br/b.txt")],
            rule: BatchRenameRule(find: "a", replace: "same"),
            existingNamesInParent: [dir: ["a.txt", "b.txt"]]
        )
        #expect(dup.rows[0].error == nil)

        let dupBoth = BatchRenamePlanner.plan(
            entries: [entry("/tmp/br/a.txt"), entry("/tmp/br/b.txt")],
            rule: BatchRenameRule(find: "[ab]", replace: "same", useRegex: true),
            existingNamesInParent: [dir: ["a.txt", "b.txt"]]
        )
        #expect(dupBoth.rows.allSatisfy { $0.error == "Duplicate target name" })

        let sibling = BatchRenamePlanner.plan(
            entries: [entry("/tmp/br/a.txt")],
            rule: BatchRenameRule(find: "a", replace: "taken"),
            existingNamesInParent: [dir: ["a.txt", "taken.txt"]]
        )
        #expect(sibling.rows[0].error == "Name already exists")

        let chain = BatchRenamePlanner.plan(
            entries: [entry("/tmp/br/doc_v01.md"), entry("/tmp/br/doc_v02.md")],
            rule: BatchRenameRule(bumpVersion: true),
            existingNamesInParent: [dir: ["doc_v01.md", "doc_v02.md"]]
        )
        #expect(chain.rows.allSatisfy { $0.error == nil })
        #expect(chain.rows.map(\.proposedName) == ["doc_v02.md", "doc_v03.md"])
    }

    @Test("two-phase apply executes chained bump and swap safely in temp dir")
    func applyChainAndSwap() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-br-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let v1 = root.appendingPathComponent("doc_v01.md")
        let v2 = root.appendingPathComponent("doc_v02.md")
        let a = root.appendingPathComponent("a.txt")
        let b = root.appendingPathComponent("b.txt")
        try Data("v1".utf8).write(to: v1)
        try Data("v2".utf8).write(to: v2)
        try Data("A".utf8).write(to: a)
        try Data("B".utf8).write(to: b)

        let chainPlan = BatchRenamePlanner.plan(
            entries: [entry(v1.path), entry(v2.path)],
            rule: BatchRenameRule(bumpVersion: true),
            existingNamesInParent: [root: ["doc_v01.md", "doc_v02.md"]]
        )
        let chainRecords = try BatchRenamePlanner.apply(rows: chainPlan.rows)
        #expect(chainRecords.count == 2)
        #expect(try String(contentsOf: root.appendingPathComponent("doc_v02.md"), encoding: .utf8) == "v1")
        #expect(try String(contentsOf: root.appendingPathComponent("doc_v03.md"), encoding: .utf8) == "v2")

        let swapRows = [
            BatchRenamePreviewRow(sourceURL: a, originalName: "a.txt", proposedName: "b.txt", destinationURL: b, error: nil, isChanged: true),
            BatchRenamePreviewRow(sourceURL: b, originalName: "b.txt", proposedName: "a.txt", destinationURL: a, error: nil, isChanged: true),
        ]
        let swapRecords = try BatchRenamePlanner.apply(rows: swapRows)
        #expect(try String(contentsOf: a, encoding: .utf8) == "B")
        #expect(try String(contentsOf: b, encoding: .utf8) == "A")

        // Verify FileUndoStack handles chained bump & swap undo cleanly.
        var stack = FileUndoStack()
        stack.push(.move(items: chainRecords))
        stack.push(.move(items: swapRecords))
        try stack.undo(using: LocalFileUndoExecutor())
        #expect(try String(contentsOf: a, encoding: .utf8) == "A")
        #expect(try String(contentsOf: b, encoding: .utf8) == "B")
        try stack.undo(using: LocalFileUndoExecutor())
        #expect(try String(contentsOf: v1, encoding: .utf8) == "v1")
        #expect(try String(contentsOf: v2, encoding: .utf8) == "v2")
    }
}
