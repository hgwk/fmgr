import Foundation
import Testing
@testable import FmgrCore

@Suite("TypeSelectMatcher")
struct TypeSelectMatcherTests {
    private let names = ["archive", "Readme.md", "report.pdf", "Résumé.txt", "zebra"]

    @Test("buffer accumulates quick input and restarts after a pause or reset")
    func bufferTimeout() {
        var buffer = TypeSelectBuffer()
        #expect(buffer.append("r", now: 10) == "r")
        #expect(buffer.append("e", now: 10.9) == "re")
        #expect(buffer.append("p", now: 11.8) == "rep")
        #expect(buffer.append("z", now: 13) == "z")
        buffer.reset()
        #expect(buffer.append("a", now: 13.1) == "a")
    }

    @Test("multi-character queries match case-insensitively and keep a matching current item")
    func multiCharacter() {
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "REP", currentIndex: nil) == 2)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "re", currentIndex: nil) == 1)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "re", currentIndex: 2) == 2)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "re", currentIndex: 4) == 1)
    }

    @Test("one character cycles through matches and wraps around")
    func singleCharacterCycles() {
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "r", currentIndex: nil) == 1)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "r", currentIndex: 1) == 2)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "rr", currentIndex: 2) == 3)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "Rrr", currentIndex: 3) == 1)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "z", currentIndex: 4) == 4)
    }

    @Test("a literal repeated prefix wins over cycling")
    func literalRepeatedPrefix() {
        #expect(TypeSelectMatcher.matchIndex(names: ["a.txt", "ab.txt", "aa.txt"], query: "aa", currentIndex: 0) == 2)
    }

    @Test("Korean prefixes match across NFC and NFD")
    func koreanNormalization() {
        let nfd = ["가계부", "보고서"].map(\.decomposedStringWithCanonicalMapping)
        let nfc = nfd.map(\.precomposedStringWithCanonicalMapping)
        #expect(TypeSelectMatcher.matchIndex(names: nfd, query: "보고", currentIndex: nil) == 1)
        #expect(TypeSelectMatcher.matchIndex(names: nfc, query: "보고".decomposedStringWithCanonicalMapping, currentIndex: nil) == 1)
    }

    @Test("no match, empty input, and stale indexes are safe")
    func noMatch() {
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "q", currentIndex: 1) == nil)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "rx", currentIndex: 1) == nil)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "", currentIndex: nil) == nil)
        #expect(TypeSelectMatcher.matchIndex(names: [], query: "r", currentIndex: 0) == nil)
        #expect(TypeSelectMatcher.matchIndex(names: names, query: "r", currentIndex: 99) == 1)
    }
}
