import Foundation
import Testing
@testable import FmgrCore

@Suite("FileUndoHistoryStore")
struct FileUndoHistoryStoreTests {
    @Test("derives sibling fileURL alongside custom sessionURL")
    func derivesSiblingPath() {
        let customSession = URL(fileURLWithPath: "/tmp/custom-dir/session.json")
        let derived = FileUndoHistoryStore.fileURL(alongside: customSession)
        #expect(derived.path == "/tmp/custom-dir/trash-undo-history.json")
    }

    @Test("round-trips only trash actions, enforces maxActions cap, and prunes disappeared batches")
    func roundTripCapAndPrune() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-trash-hist-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let store = FileUndoHistoryStore(fileURL: FileUndoHistoryStore.fileURL(alongside: root.appendingPathComponent("session.json")), maxActions: 2)
        var stack = FileUndoStack()
        // Empty save does not create a stray file.
        try store.save(from: stack)
        #expect(!fm.fileExists(atPath: store.fileURL.path))

        let trash1 = root.appendingPathComponent("t1")
        let trash2 = root.appendingPathComponent("t2")
        let trash3a = root.appendingPathComponent("t3a")
        let trash3b = root.appendingPathComponent("t3b")
        stack.push(.rename(from: root.appendingPathComponent("a"), to: root.appendingPathComponent("b")))
        stack.push(.trash(items: [FileMoveRecord(from: root.appendingPathComponent("old1"), to: trash1)]))
        stack.push(.trash(items: [FileMoveRecord(from: root.appendingPathComponent("old2"), to: trash2)]))
        stack.push(.trash(items: [
            FileMoveRecord(from: root.appendingPathComponent("old3a"), to: trash3a),
            FileMoveRecord(from: root.appendingPathComponent("old3b"), to: trash3b),
        ]))
        stack.push(.create(kind: .createFolder, items: [root.appendingPathComponent("newDir")]))

        try store.save(from: stack)
        #expect(fm.fileExists(atPath: store.fileURL.path))

        // Cap keeps only last 2 trash actions (trash2 and [trash3a, trash3b]), skipping rename & create.
        let allPresent = store.load(itemExists: { _ in true })
        #expect(allPresent.count == 2)
        #expect(allPresent[0] == .trash(items: [FileMoveRecord(from: root.appendingPathComponent("old2"), to: trash2)]))
        #expect(allPresent[1] == .trash(items: [
            FileMoveRecord(from: root.appendingPathComponent("old3a"), to: trash3a),
            FileMoveRecord(from: root.appendingPathComponent("old3b"), to: trash3b),
        ]))

        // If even one item in a batch disappears from Trash, the entire batch is pruned.
        let pruned = store.load(itemExists: { $0.path != trash3b.path })
        #expect(pruned.count == 1)
        #expect(pruned[0] == allPresent[0])
    }

    @Test("recovers cleanly from corrupt JSON and missing file")
    func corruptAndMissingRecovery() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-trash-corrupt-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let url = root.appendingPathComponent("trash-undo-history.json")
        let store = FileUndoHistoryStore(fileURL: url)
        #expect(store.load().isEmpty)

        try Data("{not valid json".utf8).write(to: url)
        #expect(store.load().isEmpty)

        try Data(#"{"version":99,"actions":[]}"#.utf8).write(to: url)
        #expect(store.load().isEmpty)
    }
}
