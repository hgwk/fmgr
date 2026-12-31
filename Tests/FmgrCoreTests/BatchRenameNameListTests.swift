import Foundation
import Testing
@testable import FmgrCore

@Suite("BatchRenameNameList")
struct BatchRenameNameListTests {
    private let dir = URL(fileURLWithPath: "/tmp/names")

    private func entries(_ names: String...) -> [FileEntry] {
        names.map { FileEntry(url: dir.appendingPathComponent($0), name: $0, isDirectory: false) }
    }

    private func parse(_ text: String, _ items: [FileEntry], siblings: Set<String> = []) -> BatchRenameNameList.Result {
        BatchRenameNameList.parse(
            text: text, entries: items, existingNamesInParent: [dir: Set(items.map(\.name)).union(siblings)]
        )
    }

    @Test("maps lines to entries in order and plans only real renames")
    func mapsLines() {
        let items = entries("a.txt", "b.txt", "c.txt")
        let result = parse("a.txt\nnotes.txt\nc.txt", items)
        #expect(result.message == nil)
        #expect(result.rows.map(\.proposedName) == ["a.txt", "notes.txt", "c.txt"])
        #expect(result.plan.map(\.originalName) == ["b.txt"])
        #expect(result.plan.first?.destinationURL.lastPathComponent == "notes.txt")
        #expect(parse(BatchRenameNameList.text(for: items.map(\.name)), items).plan.isEmpty)
    }

    @Test("accepts CRLF and exactly one trailing newline")
    func lineEndings() {
        let items = entries("a.txt", "b.txt")
        #expect(parse("x.txt\r\ny.txt\r\n", items).rows.map(\.proposedName) == ["x.txt", "y.txt"])
        #expect(parse("x.txt\ny.txt\n", items).message == nil)
        #expect(parse("x.txt\ny.txt\n\n", items).message == "Expected 2 lines, got 3")
        #expect(BatchRenameNameList.lines(in: "a\r\r\n b ") == ["a\r", " b "])
    }

    @Test("line count mismatch blocks the plan and leaves the preview untouched")
    func countMismatch() {
        let items = entries("a.txt", "b.txt")
        let short = parse("x.txt", items)
        #expect(short.message == "Expected 2 lines, got 1")
        #expect(short.rows.allSatisfy { !$0.isChanged })
        #expect(short.plan.isEmpty)
        #expect(parse("x\ny\nz", items).message == "Expected 2 lines, got 3")
        #expect(parse("x\ny", entries("a.txt")).message == "Expected 1 line, got 2")
    }

    @Test("blank middle lines are reported, never dropped")
    func blankLine() {
        let items = entries("a.txt", "b.txt", "c.txt")
        let result = parse("a.txt\n\nc.txt", items)
        #expect(result.message == "Line 2: Name is empty")
        #expect(result.plan.isEmpty)
        #expect(parse("a.txt\n  \nc.txt", items).message == "Line 2: Name is empty")
        #expect(parse("", entries("a.txt")).message == "Line 1: Name is empty")
    }

    @Test("rejects invalid names", arguments: ["a/b", "a:b", ".", "..", "a\0b", "/\u{301}x"])
    func invalidNames(name: String) {
        let result = parse("\(name)\nb.txt", entries("a.txt", "b.txt"))
        #expect(result.message?.hasPrefix("Line 1: ") == true)
        #expect(result.plan.isEmpty)
    }

    @Test("an unchanged name that already has a colon stays valid")
    func unchangedColon() {
        let result = parse("12:30.txt\nc.txt", entries("12:30.txt", "b.txt"))
        #expect(result.message == nil)
        #expect(result.plan.map(\.proposedName) == ["c.txt"])
    }

    @Test("detects duplicates across case and Unicode form, and unselected siblings")
    func collisions() {
        let items = entries("a.txt", "b.txt")
        #expect(parse("Same.txt\nsame.txt", items).message == "Line 1: Duplicate target name (+1 more)")
        #expect(parse("caf\u{E9}\ncafe\u{301}", items).message == "Line 1: Duplicate target name (+1 more)")
        #expect(parse("Taken.txt\nb.txt", items, siblings: ["taken.txt"]).message == "Line 1: Name already exists")
        #expect(parse("b.txt\na.txt", items).message == nil)
    }

    @Test("Unicode form alone is not a rename; case alone is")
    func normalizationAndCase() {
        #expect(parse("caf\u{E9}.txt", entries("cafe\u{301}.txt")).plan.isEmpty)
        let result = parse("FOO.txt", entries("foo.txt"))
        #expect(result.message == nil)
        #expect(result.plan.map(\.proposedName) == ["FOO.txt"])
    }

    @Test("names with line breaks cannot be edited as a list")
    func unlistable() {
        let items = entries("Icon\r", "b.txt")
        #expect(BatchRenameNameList.unlistableName(in: items) == "Icon\r")
        #expect(BatchRenameNameList.unlistableName(in: entries("a.txt")) == nil)
        let result = parse("Icon\r\nc.txt", items)
        #expect(result.message != nil)
        #expect(result.plan.isEmpty)
    }

    @Test("opening the list seeds from the preview but keeps an edited draft")
    func seeding() {
        let names = ["x.txt", "y.txt"]
        let open = BatchRenameNameList.textOnOpen
        #expect(open("", nil, names) == "x.txt\ny.txt")
        #expect(open("a.txt\nb.txt", "a.txt\nb.txt", names) == "x.txt\ny.txt")
        #expect(open("a.txt\nmine.txt", "a.txt\nb.txt", names) == "a.txt\nmine.txt")
        #expect(open(" \n", "a.txt\nb.txt", names) == "x.txt\ny.txt")
    }

    @Test("applies a case-only rename and a swap, then undoes both in one step")
    func applyAndUndo() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-names-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let names = ["foo.txt", "a.txt", "b.txt", "keep.txt"]
        for name in names { try Data(name.utf8).write(to: root.appendingPathComponent(name)) }
        let items = names.map { FileEntry(url: root.appendingPathComponent($0), name: $0, isDirectory: false) }

        let result = BatchRenameNameList.parse(
            text: "FOO.txt\nb.txt\na.txt\nkeep.txt\n", entries: items, existingNamesInParent: [root: Set(names)]
        )
        #expect(result.message == nil)
        let records = try BatchRenamePlanner.apply(rows: result.rows)
        #expect(records.count == 3)
        #expect(Set(try fm.contentsOfDirectory(atPath: root.path)) == ["FOO.txt", "a.txt", "b.txt", "keep.txt"])
        #expect(try String(contentsOf: root.appendingPathComponent("a.txt"), encoding: .utf8) == "b.txt")

        var stack = FileUndoStack()
        stack.push(.move(items: records))
        try stack.undo(using: LocalFileUndoExecutor())
        #expect(!stack.canUndo)
        #expect(Set(try fm.contentsOfDirectory(atPath: root.path)) == Set(names))
        #expect(try String(contentsOf: root.appendingPathComponent("a.txt"), encoding: .utf8) == "a.txt")
    }
}
