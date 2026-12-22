import Foundation
import Testing
@testable import FmgrCore

@Suite("RecentChangeTracker")
struct RecentChangeTrackerTests {
    private func entry(_ path: String, modifiedAt: Date?, isDirectory: Bool = false) -> FileEntry {
        FileEntry(
            url: URL(fileURLWithPath: path),
            name: (path as NSString).lastPathComponent,
            isDirectory: isDirectory,
            modifiedAt: modifiedAt
        )
    }

    @Test("initial non-watcher load sets baseline without highlighting")
    func initialBaselineNoHighlight() {
        var tracker = RecentChangeTracker(ttl: 60)
        let t0 = Date(timeIntervalSince1970: 1_000)
        tracker.update(
            directory: "/tmp/work",
            entries: [entry("/tmp/work/a.txt", modifiedAt: t0)],
            fromWatcher: false,
            now: t0
        )
        #expect(tracker.activeKeys(at: t0).isEmpty)
        #expect(tracker.earliestExpiration(at: t0) == nil)
    }

    @Test("watcher reload highlights new and modified files, removes deleted, and respects TTL")
    func watcherDetectsNewModifiedDeletedAndExpires() {
        var tracker = RecentChangeTracker(ttl: 60)
        let t0 = Date(timeIntervalSince1970: 1_000)
        let t1 = t0.addingTimeInterval(10)
        let t2 = t0.addingTimeInterval(25)

        tracker.update(
            directory: "/tmp/work",
            entries: [
                entry("/tmp/work/same.txt", modifiedAt: t0),
                entry("/tmp/work/mod.txt", modifiedAt: t0),
                entry("/tmp/work/del.txt", modifiedAt: t0),
            ],
            fromWatcher: false,
            now: t0
        )

        tracker.update(
            directory: "/tmp/work",
            entries: [
                entry("/tmp/work/same.txt", modifiedAt: t0),
                entry("/tmp/work/mod.txt", modifiedAt: t1),
                entry("/tmp/work/new.txt", modifiedAt: t1),
            ],
            fromWatcher: true,
            now: t1
        )

        #expect(!tracker.isHighlighted("/tmp/work/same.txt", at: t1))
        #expect(tracker.isHighlighted("/tmp/work/mod.txt", at: t1))
        #expect(tracker.isHighlighted("/tmp/work/new.txt", at: t1))
        #expect(!tracker.isHighlighted("/tmp/work/del.txt", at: t1))
        #expect(tracker.earliestExpiration(at: t1) == t1.addingTimeInterval(60))

        // Delete one highlighted file on a later watcher tick.
        tracker.update(
            directory: "/tmp/work",
            entries: [
                entry("/tmp/work/same.txt", modifiedAt: t0),
                entry("/tmp/work/mod.txt", modifiedAt: t1),
            ],
            fromWatcher: true,
            now: t2
        )
        #expect(!tracker.isHighlighted("/tmp/work/new.txt", at: t2))
        #expect(tracker.isHighlighted("/tmp/work/mod.txt", at: t2))

        // After TTL expires, highlights clear and earliestExpiration returns nil.
        let afterTTL = t1.addingTimeInterval(61)
        #expect(!tracker.isHighlighted("/tmp/work/mod.txt", at: afterTTL))
        #expect(tracker.activeKeys(at: afterTTL).isEmpty)
        #expect(tracker.earliestExpiration(at: afterTTL) == nil)
    }

    @Test("manual reload in same dir preserves unexpired highlights; changing dir clears them")
    func manualReloadAndDirectoryChange() {
        var tracker = RecentChangeTracker(ttl: 60)
        let t0 = Date(timeIntervalSince1970: 2_000)
        let t1 = t0.addingTimeInterval(5)
        let t2 = t0.addingTimeInterval(15)

        tracker.update(directory: "/tmp/dirA", entries: [], fromWatcher: false, now: t0)
        tracker.update(directory: "/tmp/dirA", entries: [entry("/tmp/dirA/a.md", modifiedAt: t1)], fromWatcher: true, now: t1)
        #expect(tracker.isHighlighted("/tmp/dirA/a.md", at: t1))

        tracker.update(directory: "/tmp/dirA", entries: [entry("/tmp/dirA/a.md", modifiedAt: t1)], fromWatcher: false, now: t2)
        #expect(tracker.isHighlighted("/tmp/dirA/a.md", at: t2))

        tracker.update(directory: "/tmp/dirB", entries: [entry("/tmp/dirB/b.md", modifiedAt: t2)], fromWatcher: false, now: t2)
        #expect(tracker.activeKeys(at: t2).isEmpty)
    }

    @Test("latestChangedPath prefers newest live change and mostRecentlyModifiedPath prefers newest file")
    func latestSelectionAndFallback() {
        var tracker = RecentChangeTracker(ttl: 60)
        let t0 = Date(timeIntervalSince1970: 3_000)
        let t1 = t0.addingTimeInterval(10)
        let t2 = t0.addingTimeInterval(20)

        let older = entry("/tmp/work/older.txt", modifiedAt: t0)
        let newer = entry("/tmp/work/newer.txt", modifiedAt: t1)
        let folder = entry("/tmp/work/folder", modifiedAt: t2, isDirectory: true)

        tracker.update(directory: "/tmp/work", entries: [older, folder], fromWatcher: false, now: t0)
        tracker.update(directory: "/tmp/work", entries: [older, newer, folder], fromWatcher: true, now: t1)

        #expect(tracker.latestChangedPath(in: [older, newer, folder], at: t1) == newer.path)
        #expect(RecentChangeTracker.mostRecentlyModifiedPath(in: [older, newer, folder]) == newer.path)
        #expect(RecentChangeTracker.mostRecentlyModifiedPath(in: [folder]) == folder.path)
    }

    @Test("canonical key matching handles NFC and NFD equivalents")
    func nfcNfdMatching() {
        var tracker = RecentChangeTracker(ttl: 60)
        let t0 = Date(timeIntervalSince1970: 4_000)
        let nfc = "/tmp/work/보고서.pdf".precomposedStringWithCanonicalMapping
        let nfd = "/tmp/work/보고서.pdf".decomposedStringWithCanonicalMapping

        tracker.update(directory: "/tmp/work", entries: [entry(nfc, modifiedAt: t0)], fromWatcher: false, now: t0)
        tracker.update(
            directory: "/tmp/work",
            entries: [entry(nfd, modifiedAt: t0.addingTimeInterval(5))],
            fromWatcher: true,
            now: t0.addingTimeInterval(5)
        )
        #expect(tracker.isHighlighted(nfc, at: t0.addingTimeInterval(5)))
        #expect(tracker.isHighlighted(nfd, at: t0.addingTimeInterval(5)))
    }
}
