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
            progress: { _, _, _ in started.withLock { $0 += 1 } }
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
            progress: { _, _, _ in started.withLock { $0 += 1 } }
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
            progress: { completed, total, name in
                reports.withLock { $0.append("\(completed)/\(total) \(name)") }
            }
        )
        #expect(reports.withLock { $0 } == ["0/3 a.txt", "1/3 b.txt", "2/3 c.txt"])
    }

    private func failure(for url: URL) -> TransferFailure {
        TransferFailure(url: url, message: FileOperationError.sourceNotFound(url.path).localizedDescription)
    }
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
