import Foundation
import Testing
@testable import FmgrCore

@Suite("FolderFromSelection")
struct FolderFromSelectionTests {
    private let fm = FileManager.default

    private func withTempFolder(_ body: (URL) throws -> Void) throws {
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-from-selection-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try body(root)
    }

    private func names(in folder: URL) throws -> [String] {
        try fm.contentsOfDirectory(atPath: folder.path).sorted()
    }

    /// Keeps undo inside the temp folder instead of the real Trash.
    private struct FakeTrashExecutor: FileUndoExecutor {
        let trash: URL
        func itemExists(at url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        func moveExact(from source: URL, to destination: URL) throws {
            try FileManager.default.moveItem(at: source, to: destination)
        }
        func trashItem(at url: URL) throws -> URL? {
            let target = trash.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
    }

    @Test("moves files and folders in, and two undos restore the original folder")
    func movesAndUndoes() throws {
        try withTempFolder { root in
            let work = root.appendingPathComponent("work")
            let trash = root.appendingPathComponent("trash")
            let sub = work.appendingPathComponent("sub")
            try fm.createDirectory(at: sub, withIntermediateDirectories: true)
            try fm.createDirectory(at: trash, withIntermediateDirectories: true)
            let file = work.appendingPathComponent("a.txt")
            try Data("a".utf8).write(to: file)

            let made = try FolderFromSelection.create(named: " Group ", in: work, moving: [file, sub])
            #expect(try names(in: work) == ["Group"])
            #expect(try names(in: made.folder) == ["a.txt", "sub"])

            var stack = FileUndoStack()
            made.undoActions.forEach { stack.push($0) }
            let executor = FakeTrashExecutor(trash: trash)
            try stack.undo(using: executor)
            #expect(try names(in: work) == ["Group", "a.txt", "sub"])
            try stack.undo(using: executor)
            #expect(try names(in: work) == ["a.txt", "sub"])
        }
    }

    @Test("rejects a taken or invalid name without moving anything", arguments: ["sub", "a/b", "  ", ".."])
    func rejectsName(name: String) throws {
        try withTempFolder { root in
            let sub = root.appendingPathComponent("sub")
            try fm.createDirectory(at: sub, withIntermediateDirectories: true)
            #expect(throws: FileOperationError.self) {
                try FolderFromSelection.create(named: name, in: root, moving: [sub])
            }
            #expect(try names(in: root) == ["sub"])
        }
    }

    @Test("a partial failure keeps the folder and undo; a total failure leaves no empty folder")
    func handlesFailures() throws {
        try withTempFolder { root in
            let file = root.appendingPathComponent("a.txt")
            let missing = root.appendingPathComponent("missing.txt")
            try Data("a".utf8).write(to: file)

            let failed = try FolderFromSelection.create(named: "None", in: root, moving: [missing])
            #expect(failed.outcome.failures.count == 1)
            #expect(failed.undoActions.isEmpty)
            #expect(try names(in: root) == ["a.txt"])

            let partial = try FolderFromSelection.create(named: "Some", in: root, moving: [missing, file])
            #expect(partial.outcome.failures.map(\.url) == [missing])
            #expect(partial.undoActions.count == 2)
            #expect(try names(in: root) == ["Some"])
            #expect(try names(in: partial.folder) == ["a.txt"])
        }
    }
}
