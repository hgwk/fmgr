import Foundation
import Testing
@testable import FmgrCore

private final class FakeUndoExecutor: FileUndoExecutor, @unchecked Sendable {
    var existing: Set<String>
    var moves: [(String, String)] = []
    var trashed: [String] = []
    var trashCounter = 0

    init(existing: [String]) {
        self.existing = Set(existing)
    }

    func itemExists(at url: URL) -> Bool {
        existing.contains(url.path)
    }

    func moveExact(from source: URL, to destination: URL) throws {
        guard existing.contains(source.path) else {
            throw FileUndoError.sourceMissing(source.lastPathComponent)
        }
        guard !existing.contains(destination.path) else {
            throw FileUndoError.destinationExists(destination.lastPathComponent)
        }
        existing.remove(source.path)
        existing.insert(destination.path)
        moves.append((source.path, destination.path))
    }

    func trashItem(at url: URL) throws -> URL? {
        guard existing.contains(url.path) else {
            throw FileUndoError.sourceMissing(url.lastPathComponent)
        }
        trashCounter += 1
        let trashURL = URL(fileURLWithPath: "/fake-trash/\(trashCounter)-\(url.lastPathComponent)")
        existing.remove(url.path)
        existing.insert(trashURL.path)
        trashed.append(url.path)
        return trashURL
    }
}

@Suite("FileUndoStack")
struct FileUndoStackTests {
    @Test("rename and move undo/redo round-trip in reverse order")
    func renameAndMoveRoundTrip() throws {
        let a = URL(fileURLWithPath: "/dir/a.txt")
        let b = URL(fileURLWithPath: "/dir/b.txt")
        let c = URL(fileURLWithPath: "/other/c.txt")
        let d = URL(fileURLWithPath: "/other/d.txt")
        let ops = FakeUndoExecutor(existing: [b.path, c.path, d.path])

        var stack = FileUndoStack()
        stack.push(.rename(from: a, to: b))
        stack.push(.move(items: [
            FileMoveRecord(from: URL(fileURLWithPath: "/dir/c.txt"), to: c),
            FileMoveRecord(from: URL(fileURLWithPath: "/dir/d.txt"), to: d),
        ]))

        #expect(stack.undoTitle == "Move")
        try stack.undo(using: ops)
        #expect(ops.moves.map(\.0) == [d.path, c.path])
        #expect(ops.itemExists(at: URL(fileURLWithPath: "/dir/c.txt")))
        #expect(stack.redoTitle == "Move")

        #expect(stack.undoTitle == "Rename")
        try stack.undo(using: ops)
        #expect(ops.itemExists(at: a))
        #expect(!ops.itemExists(at: b))

        try stack.redo(using: ops)
        #expect(ops.itemExists(at: b))
        try stack.redo(using: ops)
        #expect(ops.itemExists(at: c) && ops.itemExists(at: d))
    }

    @Test("trash undo restores and redo records new resulting trash URL")
    func trashUndoAndRedoUpdatesTrashURL() throws {
        let orig = URL(fileURLWithPath: "/dir/report.pdf")
        let firstTrash = URL(fileURLWithPath: "/fake-trash/first-report.pdf")
        let ops = FakeUndoExecutor(existing: [firstTrash.path])

        var stack = FileUndoStack()
        stack.push(.trash(items: [FileMoveRecord(from: orig, to: firstTrash)]))

        #expect(stack.undoTitle == "Move to Trash")
        try stack.undo(using: ops)
        #expect(ops.itemExists(at: orig))
        #expect(!ops.itemExists(at: firstTrash))

        let redone = try stack.redo(using: ops)
        guard case let .trash(items) = redone else {
            Issue.record("expected .trash action")
            return
        }
        #expect(items.count == 1)
        #expect(items[0].to.path == "/fake-trash/1-report.pdf")
        #expect(stack.undoStack.last == redone)
    }

    @Test("push clears redo stack and caps undo depth")
    func pushClearsRedoAndCapsDepth() throws {
        let ops = FakeUndoExecutor(existing: ["/d/3"])
        var stack = FileUndoStack(maxDepth: 2)
        stack.push(.rename(from: URL(fileURLWithPath: "/d/0"), to: URL(fileURLWithPath: "/d/1")))
        stack.push(.rename(from: URL(fileURLWithPath: "/d/1"), to: URL(fileURLWithPath: "/d/2")))
        stack.push(.rename(from: URL(fileURLWithPath: "/d/2"), to: URL(fileURLWithPath: "/d/3")))
        #expect(stack.undoStack.count == 2)
        #expect(stack.undoStack.first == .rename(from: URL(fileURLWithPath: "/d/1"), to: URL(fileURLWithPath: "/d/2")))

        try stack.undo(using: ops)
        #expect(stack.canRedo)
        stack.push(.rename(from: URL(fileURLWithPath: "/d/2"), to: URL(fileURLWithPath: "/d/4")))
        #expect(!stack.canRedo)
    }

    @Test("collision safety throws destinationExists and sourceMissing without losing history")
    func collisionSafety() {
        let orig = URL(fileURLWithPath: "/dir/a.txt")
        let moved = URL(fileURLWithPath: "/dir/b.txt")

        let bothExist = FakeUndoExecutor(existing: [orig.path, moved.path])
        var stackA = FileUndoStack()
        stackA.push(.rename(from: orig, to: moved))
        #expect(throws: FileUndoError.destinationExists("a.txt")) {
            try stackA.undo(using: bothExist)
        }
        #expect(stackA.canUndo)

        let missing = FakeUndoExecutor(existing: [])
        var stackB = FileUndoStack()
        stackB.push(.rename(from: orig, to: moved))
        #expect(throws: FileUndoError.sourceMissing("b.txt")) {
            try stackB.undo(using: missing)
        }
        #expect(stackB.canUndo)
    }

    @Test("LocalFileUndoExecutor round-trips rename and move in temp dir")
    func localExecutorTempDirSmoke() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-undo-\(UUID().uuidString)", isDirectory: true)
        let sub = root.appendingPathComponent("sub", isDirectory: true)
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let a = root.appendingPathComponent("a.txt")
        let b = root.appendingPathComponent("b.txt")
        let moved = sub.appendingPathComponent("b.txt")
        try Data("hello".utf8).write(to: a)
        try fm.moveItem(at: a, to: b)

        var stack = FileUndoStack()
        stack.push(.rename(from: a, to: b))
        try fm.moveItem(at: b, to: moved)
        stack.push(.move(items: [FileMoveRecord(from: b, to: moved)]))

        let local = LocalFileUndoExecutor()
        try stack.undo(using: local)
        #expect(fm.fileExists(atPath: b.path) && !fm.fileExists(atPath: moved.path))
        try stack.undo(using: local)
        #expect(fm.fileExists(atPath: a.path) && !fm.fileExists(atPath: b.path))
        try stack.redo(using: local)
        try stack.redo(using: local)
        #expect(fm.fileExists(atPath: moved.path))
    }
}
