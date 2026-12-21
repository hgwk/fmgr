import Foundation
import Testing
@testable import FmgrCore

struct FuzzyMatcherTests {
    @Test func ranksExactBasenameAboveScatteredPath() {
        let exact = FuzzyMatcher.score(query: "fmgr", candidate: "/Users/demo/Project/hgwk/fmgr")
        let scattered = FuzzyMatcher.score(query: "fmgr", candidate: "/Users/foo/media/guides/readme")
        #expect(exact != nil)
        #expect(scattered != nil)
        #expect((exact?.score ?? 0) > (scattered?.score ?? 0))
    }

    @Test func caseInsensitiveAndRejectsMissingLetters() {
        #expect(FuzzyMatcher.score(query: "PROJ", candidate: "/Users/demo/Project") != nil)
        #expect(FuzzyMatcher.score(query: "xyz", candidate: "/Users/demo/Project") == nil)
    }

    @Test func visitHistorySearchMergesPinnedAndFrecency() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        var history = VisitHistory()
        for _ in 0..<5 {
            history.recordVisit(path: "/tmp/frequent", at: now)
        }
        history.recordVisit(path: "/tmp/old", at: now.addingTimeInterval(-60 * 86_400))
        history.recordVisit(path: "/tmp/pinned-one", at: now)

        let emptyResults = history.search(
            query: "",
            pinnedFolders: ["/tmp/pinned-one"],
            now: now
        )
        #expect(emptyResults.first?.path == "/tmp/pinned-one")
        #expect(emptyResults.first?.source == .pinned)
        #expect(emptyResults.filter { $0.path == "/tmp/pinned-one" }.count == 1)

        let filtered = history.search(query: "freq", pinnedFolders: [], now: now)
        #expect(filtered.first?.path == "/tmp/frequent")

        let top = history.topEntries(limit: 2, now: now)
        #expect(top.first?.path == "/tmp/frequent")
    }

    @Test func visitHistoryPrunesToMaxEntries() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        var history = VisitHistory()
        for i in 0..<1_050 {
            history.recordVisit(path: "/tmp/d\(i)", at: now.addingTimeInterval(Double(i)))
        }
        #expect(history.entries.count == VisitHistory.maxEntries)
    }
}
