import Foundation
import os
import Testing
@testable import FmgrCore

struct FileTransferRunnerTests {
    private let destination = URL(fileURLWithPath: "/fake/dst", isDirectory: true)
    private let sources = ["a.txt", "b.txt", "c.txt"].map { URL(fileURLWithPath: "/fake/src/\($0)") }

    private func dest(_ name: String) -> URL { destination.appendingPathComponent(name) }

    @Test func copyKeepsCompletedItemsWhenOneFails() {
        let engine = StubEngine(failingNames: ["b.txt"])
        let outcome = FileTransferRunner.copyItems(sources, toDirectory: destination, using: engine)
        #expect(outcome.urls == [dest("a.txt"), dest("c.txt")])
        #expect(outcome.moveRecords.isEmpty)
        #expect(outcome.failures == [failure(for: sources[1])])
        #expect(!outcome.wasCancelled)
    }

    @Test func moveKeepsUndoRecordsWhenOneFails() {
        let engine = StubEngine(failingNames: ["c.txt"])
        let outcome = FileTransferRunner.moveItems(sources, toDirectory: destination, using: engine)
        #expect(outcome.urls == [dest("a.txt"), dest("b.txt")])
        #expect(outcome.moveRecords == [
            FileMoveRecord(from: sources[0], to: dest("a.txt")),
            FileMoveRecord(from: sources[1], to: dest("b.txt")),
        ])
        #expect(outcome.failures == [failure(for: sources[2])])
        #expect(!outcome.wasCancelled)
    }

    @Test func trashKeepsUndoRecordsWhenOneFails() {
        let engine = StubEngine(failingNames: ["b.txt"])
        let outcome = FileTransferRunner.trashItems(sources, using: engine)
        #expect(outcome.urls == [sources[0], sources[2]])
        #expect(outcome.moveRecords == [
            FileMoveRecord(from: sources[0], to: StubEngine.trashed("a.txt")),
            FileMoveRecord(from: sources[2], to: StubEngine.trashed("c.txt")),
        ])
        #expect(outcome.failures == [failure(for: sources[1])])
    }

    @Test func moveIntoSameFolderCreatesNoUndoRecord() {
        let sameFolder = URL(fileURLWithPath: "/fake/src", isDirectory: true)
        let outcome = FileTransferRunner.moveItems([sources[0]], toDirectory: sameFolder, using: StubEngine())
        #expect(outcome.urls.count == 1)
        #expect(outcome.moveRecords.isEmpty)
    }

    @Test func cancellationStopsBeforeNextItemAndKeepsRecords() {
        let started = OSAllocatedUnfairLock(initialState: 0)
        let outcome = FileTransferRunner.moveItems(
            sources,
            toDirectory: destination,
            using: StubEngine(),
            isCancelled: { started.withLock { $0 } == 2 },
            progress: { _ in started.withLock { $0 += 1 } }
        )
        #expect(outcome.wasCancelled)
        #expect(outcome.urls == [dest("a.txt"), dest("b.txt")])
        #expect(outcome.moveRecords.count == 2)
        #expect(outcome.failures.isEmpty)
        #expect(started.withLock { $0 } == 2)
    }

    @Test func cancellationAfterLastItemIsNotReportedAsCancelled() {
        let started = OSAllocatedUnfairLock(initialState: 0)
        let outcome = FileTransferRunner.copyItems(
            sources,
            toDirectory: destination,
            using: StubEngine(),
            isCancelled: { started.withLock { $0 } == 3 },
            progress: { _ in started.withLock { $0 += 1 } }
        )
        #expect(!outcome.wasCancelled)
        #expect(outcome.urls.count == 3)
    }

    @Test func progressReportsProcessedCountIncludingFailures() {
        let reports = OSAllocatedUnfairLock(initialState: [String]())
        _ = FileTransferRunner.copyItems(
            sources,
            toDirectory: destination,
            using: StubEngine(failingNames: ["a.txt"]),
            progress: { item in
                reports.withLock { $0.append("\(item.completed)/\(item.total) \(item.currentName)") }
            }
        )
        #expect(reports.withLock { $0 } == ["0/3 a.txt", "1/3 b.txt", "2/3 c.txt"])
    }

    private func failure(for url: URL) -> TransferFailure {
        TransferFailure(url: url, message: FileOperationError.sourceNotFound(url.path).localizedDescription)
    }
}

struct FileTransferConflictTests {
    @Test func skipLeavesConflictUntouchedAndContinues() throws {
        let disk = try ConflictDisk()
        defer { disk.cleanUp() }
        let outcome = FileTransferRunner.moveItems([disk.incoming, disk.other], toDirectory: disk.dst, resolution: .skip, using: disk)
        #expect(outcome.skipped == [disk.incoming])
        #expect(outcome.failures.isEmpty)
        #expect(outcome.urls.map(\.lastPathComponent) == ["other.txt"])
        #expect(disk.text(disk.target) == "old")
        #expect(disk.text(disk.incoming) == "new")
    }

    @Test func keepBothUsesACopyName() throws {
        let disk = try ConflictDisk()
        defer { disk.cleanUp() }
        let outcome = FileTransferRunner.copyItems([disk.incoming], toDirectory: disk.dst, resolution: .keepBoth, using: disk)
        #expect(outcome.urls.map(\.lastPathComponent) == ["a copy.txt"])
        #expect(outcome.replacePlacements.isEmpty)
        #expect(disk.text(disk.target) == "old")
    }

    @Test(arguments: [true, false])
    func replaceUndoesAndRedoesInOneStep(isMove: Bool) throws {
        let disk = try ConflictDisk()
        defer { disk.cleanUp() }
        let sources = [disk.incoming, disk.other]
        let outcome = isMove
            ? FileTransferRunner.moveItems(sources, toDirectory: disk.dst, resolution: .replace, using: disk)
            : FileTransferRunner.copyItems(sources, toDirectory: disk.dst, resolution: .replace, using: disk)
        #expect(outcome.failures.isEmpty)
        #expect(disk.text(disk.target) == "new")
        #expect(disk.itemExists(at: disk.incoming) == !isMove)

        var stack = FileUndoStack()
        stack.push(.replace(items: outcome.replacePlacements))
        try stack.undo(using: disk)
        #expect(!stack.canUndo)
        #expect(disk.text(disk.target) == "old")
        #expect(disk.text(disk.incoming) == "new")
        #expect(disk.names(in: disk.dst) == ["a.txt"])

        try stack.redo(using: disk)
        #expect(disk.text(disk.target) == "new")
        #expect(disk.names(in: disk.dst) == ["a.txt", "other.txt"])
        try stack.undo(using: disk)
        #expect(disk.text(disk.target) == "old")
    }

    @Test(arguments: [true, false])
    func replaceLeavesEverythingInPlaceWhenTrashFails(isMove: Bool) throws {
        var disk = try ConflictDisk()
        defer { disk.cleanUp() }
        disk.failsTrash = true
        let outcome = isMove
            ? FileTransferRunner.moveItems([disk.incoming], toDirectory: disk.dst, resolution: .replace, using: disk)
            : FileTransferRunner.copyItems([disk.incoming], toDirectory: disk.dst, resolution: .replace, using: disk)
        #expect(outcome.urls.isEmpty)
        #expect(outcome.failures.count == 1)
        #expect(disk.text(disk.target) == "old")
        #expect(disk.text(disk.incoming) == "new")
        #expect(disk.names(in: disk.dst) == ["a.txt"])
    }

    @Test func replaceRestoresOriginalWhenPlacementFails() throws {
        let disk = try ConflictDisk()
        defer { disk.cleanUp() }
        let staging = FailingPlacementStaging(blocked: disk.target)
        let outcome = FileTransferRunner.copyItems([disk.incoming], toDirectory: disk.dst, resolution: .replace, using: disk, staging: staging)
        #expect(outcome.failures.count == 1)
        #expect(disk.text(disk.target) == "old")
        #expect(disk.names(in: disk.dst) == ["a.txt"])
    }

    @Test func replaceNeverTouchesAFolder() throws {
        let disk = try ConflictDisk()
        defer { disk.cleanUp() }
        let folder = disk.dst.appendingPathComponent("other.txt", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let outcome = FileTransferRunner.moveItems([disk.other], toDirectory: disk.dst, resolution: .replace, using: disk)
        #expect(outcome.failures.count == 1)
        #expect(disk.directoryExists(at: folder))
        #expect(disk.text(disk.other) == "other")
    }

    @Test func replaceKeepsBothSameNamedIncomingFiles() throws {
        let disk = try ConflictDisk()
        defer { disk.cleanUp() }
        let nested = disk.root.appendingPathComponent("src2", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        let twin = nested.appendingPathComponent("a.txt")
        try Data("twin".utf8).write(to: twin)
        let outcome = FileTransferRunner.copyItems([disk.incoming, twin], toDirectory: disk.dst, resolution: .replace, using: disk)
        #expect(outcome.failures.isEmpty)
        #expect(disk.text(disk.target) == "new")
        #expect(disk.text(disk.dst.appendingPathComponent("a copy.txt")) == "twin")
    }
}

/// Fails only the final step that gives the staged file its real name.
private struct FailingPlacementStaging: ReplaceStaging {
    let blocked: URL
    private let local = LocalReplaceStaging()

    init(blocked: URL) { self.blocked = blocked }

    func copyExact(from source: URL, to destination: URL) throws { try local.copyExact(from: source, to: destination) }
    func moveExact(from source: URL, to destination: URL) throws {
        if destination.path == blocked.path, source.lastPathComponent.hasPrefix(".fmgr-replace-") {
            throw FileOperationError.alreadyExists(blocked.lastPathComponent)
        }
        try local.moveExact(from: source, to: destination)
    }
    func removeStagedCopy(at url: URL) throws { try local.removeStagedCopy(at: url) }
}

private struct StubEngine: FileSystemEngine {
    var failingNames: Set<String> = []

    static func trashed(_ name: String) -> URL { URL(fileURLWithPath: "/fake/trash/\(name)") }

    private func check(_ url: URL) throws {
        if failingNames.contains(url.lastPathComponent) { throw FileOperationError.sourceNotFound(url.path) }
    }

    func trashItem(at url: URL) throws -> URL? {
        try check(url)
        return Self.trashed(url.lastPathComponent)
    }

    func copyItem(at source: URL, toDirectory destination: URL) throws -> URL {
        try check(source)
        return destination.appendingPathComponent(source.lastPathComponent)
    }

    func moveItem(at source: URL, toDirectory destination: URL) throws -> URL {
        try check(source)
        return destination.appendingPathComponent(source.lastPathComponent)
    }

    func contents(of directory: URL, includeHidden: Bool) throws -> [FileEntry] { [] }
    func directoryExists(at url: URL) -> Bool { true }
    func itemExists(at url: URL) -> Bool { true }
    func childDirectories(of directory: URL, includeHidden: Bool) throws -> [URL] { [] }
    func createFolder(named name: String, in directory: URL) throws -> URL { directory.appendingPathComponent(name) }
    func renameItem(at url: URL, to newName: String) throws -> URL { url }
}
