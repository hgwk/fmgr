import CoreServices
import Foundation
import Testing
@testable import FmgrCore

@Suite("Single-flight reload")
struct SingleFlightReloadTests {
    @Test("changes during a run lead to exactly one more run")
    func coalesces() throws {
        var flight = SingleFlightReload()
        let started = flight.beginIfIdle(), first = try #require(started)
        let overlapping = (0..<5).compactMap { _ in flight.beginIfIdle() }
        #expect(overlapping.isEmpty)
        let needsFollowUp = flight.finish(first)
        #expect(needsFollowUp)
        let restarted = flight.beginIfIdle(), second = try #require(restarted)
        let needsThird = flight.finish(second)
        #expect(!needsThird)
        #expect(flight.activeID == nil)
    }

    @Test("an explicit run replaces the active one and clears what it had pending")
    func explicitReplaces() throws {
        var flight = SingleFlightReload()
        let started = flight.beginIfIdle(), stale = try #require(started)
        _ = flight.beginIfIdle()
        #expect(flight.isDirty)
        let explicit = flight.begin()
        #expect(!flight.isDirty)
        // The cancelled run ends later; it must neither start a follow-up nor free the slot.
        let staleResult = flight.finish(stale)
        #expect(!staleResult)
        #expect(flight.activeID == explicit)
        let overlapping = flight.beginIfIdle()
        #expect(overlapping == nil)
        let results = [flight.finish(explicit), flight.finish(explicit)]
        #expect(results == [true, false])
    }

    @Test("an unreadable folder differs from an empty one")
    func errorIsCompared() {
        let empty = LoadedFolder(path: "/mock/a", entries: [])
        #expect(empty == LoadedFolder(path: "/mock/a", entries: []))
        #expect(empty != LoadedFolder(path: "/mock/a", entries: [], error: "No permission"))
        #expect(empty != LoadedFolder(path: "/mock/b", entries: []))
    }

    @Test("only direct children match", arguments: [
        ("/mock/a", "/mock/a/f.txt", true), ("/mock/a", "/mock/a", false), ("/mock/a", "/mock/a/b/f.txt", false),
        ("/mock/a", "/mock/ab/f.txt", false), ("/mock/a", "/mock/b/f.txt", false), ("/", "/f.txt", true), ("/", "/a/f.txt", false),
        ("/mock/가나", "/mock/" + "가나".decomposedStringWithCanonicalMapping + "/f.txt", true),
    ])
    func filter(folder: String, path: String, expected: Bool) {
        #expect(DirectChildEventFilter(folder: folder).matches(path, flags: 0) == expected)
    }

    @Test("dropped events count only when they may concern a direct child")
    func droppedEvents() {
        let filter = DirectChildEventFilter(folder: "/mock/a"), dropped = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)
        #expect(filter.matches("/", flags: dropped))
        #expect(filter.matches("/mock/a/", flags: dropped))
        #expect(!filter.matches("/mock/a/b/c", flags: dropped))
    }
}
