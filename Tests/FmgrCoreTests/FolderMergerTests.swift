import Foundation
import os
import Testing
@testable import FmgrCore

struct FolderMergerTests {
    @Test(arguments: [true, false], [true, false])
    func mergeUndoesAndRedoesInOneStep(isMove: Bool, isCrossVolume: Bool) throws {
        let disk = try MergeDisk(isCrossVolume: isCrossVolume)
        defer { disk.cleanUp() }
        try FinderTags.write([FinderTag(name: "Mock", color: .red)], path: disk.source.path)
        let before = (disk.tree(disk.source), disk.tree(disk.target))

        let outcome = disk.merge(isMove: isMove)
        #expect(outcome.failures.isEmpty)
        #expect(outcome.urls == [disk.target])
        let merged = [
            "both.txt": "new", "sub": "/", "sub/deep.txt": "new deep", "sub/only-old.txt": "old",
            "only-old.txt": "old", "only-new.txt": "new", "tree": "/", "tree/leaf.txt": "leaf", "empty": "/",
        ]
        #expect(disk.tree(disk.target) == merged)
        #expect(disk.exists(disk.source) == !isMove)
        #expect(Set(disk.trashedFiles()) == ["old", "old deep"])

        var stack = FileUndoStack()
        stack.push(try #require(isMove ? outcome.moveUndoAction : outcome.copyUndoAction))
        #expect(stack.undoTitle == "Merge")
        for _ in 0..<2 {
            try stack.undo(using: disk.engine)
            #expect(!stack.canUndo)
            #expect(disk.tree(disk.source) == before.0)
            #expect(disk.tree(disk.target) == before.1)
            #expect(FinderTags.read(path: disk.source.path) == [FinderTag(name: "Mock", color: .red)])
            try stack.redo(using: disk.engine)
            #expect(disk.tree(disk.target) == merged)
            #expect(disk.exists(disk.source) == !isMove)
        }
    }

    @Test func moveKeepsSourceFolderWhenAnItemFails() throws {
        let disk = try MergeDisk()
        defer { disk.cleanUp() }
        // A file meets a folder, and a folder meets a file.
        try disk.write("x", to: disk.source.appendingPathComponent("clash"))
        try disk.write("y", to: disk.target.appendingPathComponent("clash/inner.txt"))
        try disk.write("z", to: disk.source.appendingPathComponent("turned/inner.txt"))
        try disk.write("w", to: disk.target.appendingPathComponent("turned"))
        let before = (disk.tree(disk.source), disk.tree(disk.target))

        let outcome = disk.merge(isMove: true)
        #expect(outcome.urls.isEmpty)
        #expect(outcome.failures.map(\.url.lastPathComponent) == ["clash", "turned"])
        #expect(disk.tree(disk.source) == ["clash": "x", "turned": "/", "turned/inner.txt": "z"])
        #expect(disk.text("clash/inner.txt") == "y")
        #expect(disk.text("turned") == "w")
        #expect(disk.text("both.txt") == "new")

        var stack = FileUndoStack()
        stack.push(try #require(outcome.moveUndoAction))
        try stack.undo(using: disk.engine)
        #expect(disk.tree(disk.source) == before.0)
        #expect(disk.tree(disk.target) == before.1)
    }

    @Test(arguments: [true, false])
    func cancellingKeepsMergedItemsUndoable(isMove: Bool) throws {
        let disk = try MergeDisk(isCrossVolume: true)
        defer { disk.cleanUp() }
        try Data(count: 8 << 20).write(to: disk.source.appendingPathComponent("huge.bin"))
        let before = (disk.tree(disk.source), disk.tree(disk.target))
        let isStopped = OSAllocatedUnfairLock(initialState: false)
        // Stops inside huge.bin, after both.txt and empty.
        let outcome = disk.merge(isMove: isMove, isCancelled: { isStopped.withLock { $0 } }) { progress in
            if progress.currentName == "huge.bin", progress.copiedBytes != nil { isStopped.withLock { $0 = true } }
        }
        #expect(outcome.wasCancelled)
        #expect(outcome.urls.isEmpty)
        #expect(outcome.failures.isEmpty)
        #expect(disk.exists(disk.source))
        #expect(disk.text("both.txt") == "new")
        #expect(disk.text("only-new.txt") == nil)
        #expect(Set(disk.tree(disk.target).keys) == ["both.txt", "empty", "only-old.txt", "sub", "sub/deep.txt", "sub/only-old.txt"])

        var stack = FileUndoStack()
        stack.push(try #require(isMove ? outcome.moveUndoAction : outcome.copyUndoAction))
        try stack.undo(using: disk.engine)
        #expect(disk.tree(disk.source) == before.0)
        #expect(disk.tree(disk.target) == before.1)
    }

    @Test func linksAreMergedAsLinksAndNeverFollowed() throws {
        let disk = try MergeDisk()
        defer { disk.cleanUp() }
        let outside = disk.engine.root.appendingPathComponent("outside", isDirectory: true)
        try disk.write("safe", to: outside.appendingPathComponent("kept.txt"))
        for (folder, name) in [(disk.source, "link"), (disk.target, "link"), (disk.source, "only-old.txt"), (disk.target, "tree")] {
            let link = folder.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        }
        let outcome = disk.merge(isMove: true)
        // The folder "tree" meets a link to a folder, which must not be written through.
        #expect(outcome.failures.map(\.url.lastPathComponent) == ["tree"])
        #expect(disk.tree(outside) == ["kept.txt": "safe"])
        #expect(disk.tree(disk.target)["link"] == "-> \(outside.path)")
        #expect(disk.tree(disk.target)["only-old.txt"] == "-> \(outside.path)")
        #expect(disk.tree(disk.source) == ["tree": "/", "tree/leaf.txt": "leaf"])
    }

    @Test func packagesAreReplacedWholeInsteadOfMixed() throws {
        let disk = try MergeDisk()
        defer { disk.cleanUp() }
        try disk.write("new", to: disk.source.appendingPathComponent("Mock.app/new.txt"))
        try disk.write("old", to: disk.target.appendingPathComponent("Mock.app/old.txt"))
        let outcome = disk.merge(isMove: false)
        #expect(outcome.failures.isEmpty)
        #expect(disk.tree(disk.target.appendingPathComponent("Mock.app")) == ["new.txt": "new"])
    }

    @Test func topLevelMergeRefusesEverythingButTwoFolders() throws {
        let disk = try MergeDisk()
        defer { disk.cleanUp() }
        let (src, dst) = (disk.source.deletingLastPathComponent(), disk.engine.dst)
        try disk.write("f", to: src.appendingPathComponent("one"))
        try disk.write("d", to: dst.appendingPathComponent("one/in.txt"))
        try disk.write("d", to: src.appendingPathComponent("two/in.txt"))
        try disk.write("f", to: dst.appendingPathComponent("two"))
        try FileManager.default.createSymbolicLink(at: src.appendingPathComponent("three"), withDestinationURL: disk.source)
        try disk.write("d", to: dst.appendingPathComponent("three/in.txt"))
        let before = disk.tree(disk.engine.root)
        for name in ["one", "two", "three"] {
            let item = src.appendingPathComponent(name)
            #expect(!FolderMerger.canMerge(item, into: dst.appendingPathComponent(name)))
            let outcome = FileTransferRunner.moveItems([item], toDirectory: dst, resolution: .merge, using: disk.engine)
            #expect(outcome.failures.count == 1)
            #expect(outcome.moveUndoAction == nil)
        }
        #expect(disk.tree(disk.engine.root) == before)
    }

    @Test func nestedFoldersAreNeverMerged() throws {
        let disk = try MergeDisk()
        defer { disk.cleanUp() }
        let inner = disk.source.appendingPathComponent("a/Project", isDirectory: true)
        try disk.write("i", to: inner.appendingPathComponent("i.txt"))
        let alias = disk.engine.root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: disk.source.appendingPathComponent("a"))
        #expect(!FolderMerger.canMerge(disk.source, into: disk.source))
        #expect(!FolderMerger.canMerge(disk.source, into: inner))
        #expect(!FolderMerger.canMerge(inner, into: disk.source))
        let before = disk.tree(disk.engine.root)
        for folder in [alias, inner.deletingLastPathComponent()] {
            let outcome = FileTransferRunner.copyItems([disk.source], toDirectory: folder, resolution: .merge, using: disk.engine)
            #expect(outcome.failures.count == 1)
        }
        #expect(disk.tree(disk.engine.root) == before)
    }

    @Test func undoNeverTrashesTheExistingFolder() throws {
        let disk = try MergeDisk()
        defer { disk.cleanUp() }
        let src = disk.source.deletingLastPathComponent()
        for folder in [src, disk.engine.dst] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("bare"), withIntermediateDirectories: false)
        }
        let outcome = FileTransferRunner.copyItems([src.appendingPathComponent("bare")], toDirectory: disk.engine.dst, resolution: .merge, using: disk.engine)
        #expect(outcome.urls.map(\.lastPathComponent) == ["bare"])
        #expect(outcome.copyUndoAction == nil)
    }

    @Test func failedTrashLeavesExistingFilesInPlace() throws {
        let disk = try MergeDisk(failsTrash: true)
        defer { disk.cleanUp() }
        let outcome = disk.merge(isMove: true)
        #expect(Set(outcome.failures.map(\.url.lastPathComponent)) == ["both.txt", "deep.txt"])
        #expect(disk.text("both.txt") == "old")
        #expect(disk.text("only-new.txt") == "new")
        #expect(disk.tree(disk.source) == ["both.txt": "new", "sub": "/", "sub/deep.txt": "new deep"])
    }
}

/// A "Project" folder on both sides, with a private trash.
private struct MergeDisk {
    let engine: ConflictDisk
    let isCrossVolume: Bool
    var source: URL { engine.incoming.deletingLastPathComponent().appendingPathComponent("Project", isDirectory: true) }
    var target: URL { engine.dst.appendingPathComponent("Project") }

    init(isCrossVolume: Bool = false, failsTrash: Bool = false) throws {
        var engine = try ConflictDisk()
        engine.local = LocalFileSystemEngine(forcesByteCopy: isCrossVolume)
        engine.failsTrash = failsTrash
        self.engine = engine
        self.isCrossVolume = isCrossVolume
        for (path, text) in ["both.txt": "new", "only-new.txt": "new", "sub/deep.txt": "new deep", "tree/leaf.txt": "leaf"] {
            try write(text, to: source.appendingPathComponent(path))
        }
        try FileManager.default.createDirectory(at: source.appendingPathComponent("empty"), withIntermediateDirectories: false)
        for (path, text) in ["both.txt": "old", "only-old.txt": "old", "sub/deep.txt": "old deep", "sub/only-old.txt": "old"] {
            try write(text, to: target.appendingPathComponent(path))
        }
    }

    func merge(
        isMove: Bool,
        isCancelled: @escaping @Sendable () -> Bool = { false },
        progress: FileTransferRunner.Progress? = nil
    ) -> TransferOutcome {
        let staging = LocalReplaceStaging(forcesByteCopy: isCrossVolume)
        return isMove
            ? FileTransferRunner.moveItems([source], toDirectory: engine.dst, resolution: .merge, using: engine, staging: staging, isCancelled: isCancelled, progress: progress)
            : FileTransferRunner.copyItems([source], toDirectory: engine.dst, resolution: .merge, using: engine, staging: staging, isCancelled: isCancelled, progress: progress)
    }

    func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func text(_ path: String) -> String? { engine.text(target.appendingPathComponent(path)) }
    func exists(_ url: URL) -> Bool { engine.itemExists(at: url) }
    func cleanUp() { engine.cleanUp() }

    /// Every item by relative path: text for files, "/" for folders, "-> target" for links.
    func tree(_ folder: URL) -> [String: String] {
        let fm = FileManager.default
        var items: [String: String] = [:]
        for path in (try? fm.subpathsOfDirectory(atPath: folder.path)) ?? [] {
            let url = folder.appendingPathComponent(path)
            if let link = try? fm.destinationOfSymbolicLink(atPath: url.path) {
                items[path] = "-> \(link)"
            } else {
                items[path] = engine.directoryExists(at: url) ? "/" : (engine.text(url) ?? "")
            }
        }
        return items
    }

    func trashedFiles() -> [String] { tree(engine.trash).values.filter { $0 != "/" } }
}
