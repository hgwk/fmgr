import Foundation
import os
import Testing
@testable import FmgrCore

@Suite("FolderSizeListing")
struct FolderSizeListingTests {
    private let tab = TabState(path: "/tmp/sample")

    private func folder(_ name: String, isSymlink: Bool = false, modified: TimeInterval = 100) -> FileEntry {
        FileEntry(
            url: URL(fileURLWithPath: "/tmp/sample/\(name)"), name: name, isDirectory: true,
            isSymlink: isSymlink, modifiedAt: Date(timeIntervalSince1970: modified), kind: "Folder"
        )
    }

    private func file(_ name: String, size: Int64) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: "/tmp/sample/\(name)"), name: name, isDirectory: false, size: size)
    }

    private func result(_ bytes: Int64, cloud: Int = 0, truncated: Bool = false, unreadable: Int = 0) -> FolderSizeResult {
        FolderSizeResult(
            bytes: bytes, fileCount: 1, folderCount: 0, skippedCloudCount: cloud, truncated: truncated,
            truncationReason: truncated ? "maxEntries (3)" : nil, unreadableCount: unreadable
        )
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Collects updates until the run ends or stops being current.
    private func finish(_ listing: inout FolderSizeListing, _ batch: FolderSizeBatch) async -> FolderSizeListing.Update? {
        for _ in 0..<500 {
            guard let update = listing.absorb(batch) else { return nil }
            if update.isFinished { return update }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    @Test("exact sizes are plain and lower bounds carry a mark and a note")
    func columnText() {
        let exact = result(14_200_000)
        #expect(!exact.isPartial)
        #expect(exact.columnText == exact.formattedSize)
        #expect(exact.detailNote == nil)

        for partial in [result(14_200_000, truncated: true), result(14_200_000, cloud: 2), result(14_200_000, unreadable: 1)] {
            #expect(partial.columnText == "≥ \(exact.formattedSize)")
            #expect(FolderSizeListing.Cell.size(partial).toolTip?.contains(partial.detailNote ?? "missing") == true)
        }
        #expect(FolderSizeListing.Cell.pending.text == "…")
    }

    @Test("Sort by Size orders calculated folders, keeps the rest below them, and leaves files as before")
    func sortWithFolderSizes() {
        let entries = [file("big.bin", size: 900), folder("b"), folder("unknown-2"), folder("a"), file("small.bin", size: 5), folder("unknown-1"), folder("c")]
        let sizes: [String: Int64] = ["/tmp/sample/a": 50, "/tmp/sample/b": 700, "/tmp/sample/c": 50]
        func names(_ key: FileSortKey, _ ascending: Bool, _ sizes: [String: Int64]) -> [String] {
            FileEntry.sort(entries, key: key, ascending: ascending, folderSizes: sizes).map(\.name)
        }
        #expect(names(.size, false, sizes) == ["b", "a", "c", "unknown-1", "unknown-2", "big.bin", "small.bin"])
        #expect(names(.size, true, sizes) == ["a", "c", "b", "unknown-1", "unknown-2", "small.bin", "big.bin"])
        #expect(names(.name, true, sizes) == FileEntry.sort(entries, key: .name, ascending: true).map(\.name))
        #expect(names(.size, false, [:]) == FileEntry.sort(entries, key: .size, ascending: false).map(\.name))
    }

    @Test("nothing starts without a real subfolder")
    func emptyFolderSet() {
        var listing = FolderSizeListing()
        #expect(listing.begin(in: tab, entries: []) == nil)
        #expect(listing.begin(in: tab, entries: [file("a.txt", size: 1), folder("link", isSymlink: true)]) == nil)
        #expect(listing.isEmpty)
    }

    @Test("sizes arrive per folder, but the sort order changes only at the end")
    func sortBytesSettleAtCompletion() async {
        var listing = FolderSizeListing()
        let release = OSAllocatedUnfairLock(initialState: false)
        let measured = result(10)
        let batch = listing.begin(in: tab, entries: [folder("fast"), folder("slow"), folder("closed")]) { path, _ in
            if path.hasSuffix("closed") { return nil }
            while path.hasSuffix("slow") && !release.withLock({ $0 }) { usleep(2_000) }
            return measured
        }!
        #expect(listing.cell(for: "/tmp/sample/fast") == .pending)
        batch.start()
        #expect(await waitUntil { _ = listing.absorb(batch); return listing.cell(for: "/tmp/sample/fast") == .size(measured) })
        #expect(listing.cell(for: "/tmp/sample/slow") == .pending)
        #expect(listing.sortBytes.isEmpty)

        release.withLock { $0 = true }
        let last = await finish(&listing, batch)
        #expect(last?.total == 3)
        #expect(!listing.isCalculating)
        #expect(listing.sortBytes == ["/tmp/sample/fast": 10, "/tmp/sample/slow": 10])
        #expect(listing.cell(for: "/tmp/sample/closed") == nil)
    }

    @Test("reset and a newer run stop the running walks and ignore their results")
    func staleRunIsCancelled() async {
        var listing = FolderSizeListing()
        let started = OSAllocatedUnfairLock(initialState: 0)
        let stopped = OSAllocatedUnfairLock(initialState: 0)
        let entries = (1...9).map { folder("f\($0)") }
        let measured = result(10)
        let endless: FolderSizeBatch.Measure = { _, isCancelled in
            started.withLock { $0 += 1 }
            while !isCancelled() { usleep(2_000) }
            stopped.withLock { $0 += 1 }
            return measured
        }
        let first = listing.begin(in: tab, entries: entries, measure: endless)!
        first.start()
        #expect(await waitUntil { started.withLock { $0 } == FolderSizeBatch.maxConcurrent })

        let second = listing.begin(in: tab, entries: entries, measure: { _, _ in measured })!
        #expect(first.isCancelled)
        #expect(await waitUntil { stopped.withLock { $0 } == FolderSizeBatch.maxConcurrent })
        #expect(listing.absorb(first) == nil)
        #expect(first.drain().results.isEmpty)
        #expect(started.withLock { $0 } == FolderSizeBatch.maxConcurrent)

        listing.reset()
        #expect(second.isCancelled)
        #expect(listing.absorb(second) == nil)
        #expect(listing.isEmpty)
    }

    @Test("sizes belong to one tab and folder")
    func staleness() {
        var listing = FolderSizeListing()
        #expect(!listing.isStale(for: tab))
        _ = listing.begin(in: tab, entries: [folder("a")])
        #expect(!listing.isStale(for: tab))
        #expect(listing.isStale(for: TabState(path: "/tmp/sample")))
        #expect(listing.isStale(for: TabState(id: tab.id, path: "/tmp/other")))
    }

    @Test("a refresh forgets removed and modified folders only")
    func keepUnchanged() async {
        var listing = FolderSizeListing()
        let measured = result(10)
        let batch = listing.begin(in: tab, entries: [folder("same"), folder("changed"), folder("removed")], measure: { _, _ in measured })!
        batch.start()
        _ = await finish(&listing, batch)
        listing.keepUnchanged(in: [folder("same"), folder("changed", modified: 200), folder("new")])
        #expect(listing.sortBytes == ["/tmp/sample/same": 10])
        #expect(listing.cell(for: "/tmp/sample/changed") == nil)
        #expect(listing.cell(for: "/tmp/sample/new") == nil)
    }

    @Test("real folders: links are skipped, unreadable content makes the size a lower bound")
    func measuresLocalFolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-sizes-\(UUID().uuidString)", isDirectory: true)
        let real = root.appendingPathComponent("real"), locked = real.appendingPathComponent("locked"), link = root.appendingPathComponent("link")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
            try? fm.removeItem(at: root)
        }
        try Data(repeating: 1, count: 300).write(to: real.appendingPathComponent("a.bin"))
        try fm.createSymbolicLink(at: link, withDestinationURL: real)

        #expect(FolderSizeBatch.measureLocalFolder(link.path, { false }) == nil)
        #expect(FolderSizeBatch.measureLocalFolder(real.path, { true }) == nil)
        #expect(FolderSizeBatch.measureLocalFolder(real.path, { false })?.isPartial == false)

        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        let measured = FolderSizeBatch.measureLocalFolder(real.path, { false })
        let partial = try #require(measured)
        #expect(partial.bytes == 300)
        #expect(partial.unreadableCount == 1)
        #expect(partial.isPartial)
    }
}
