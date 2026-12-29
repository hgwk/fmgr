import Foundation
import Testing
@testable import FmgrCore

@Suite("SelectionPatternMatcher")
struct SelectionPatternMatcherTests {
    @Test("invertedPaths handles empty, none, all, and partial selections preserving order")
    func invertedSelectionBasics() {
        let all = ["/tmp/a.txt", "/tmp/b.png", "/tmp/c.md", "/tmp/d.pdf"]
        #expect(SelectionPatternMatcher.invertedPaths(allPaths: [], selectedPaths: []) == [])
        #expect(SelectionPatternMatcher.invertedPaths(allPaths: all, selectedPaths: []) == all)
        #expect(SelectionPatternMatcher.invertedPaths(allPaths: all, selectedPaths: Set(all)) == [])
        #expect(
            SelectionPatternMatcher.invertedPaths(allPaths: all, selectedPaths: ["/tmp/b.png", "/tmp/d.pdf"])
                == ["/tmp/a.txt", "/tmp/c.md"]
        )
    }

    @Test("invertedPaths compares Korean NFC and NFD paths consistently")
    func invertedSelectionKoreanNormalization() {
        let nfc = "/tmp/보고서.pdf".precomposedStringWithCanonicalMapping
        let nfd = "/tmp/보고서.pdf".decomposedStringWithCanonicalMapping
        let keep = "/tmp/메모.md".precomposedStringWithCanonicalMapping
        #expect(
            SelectionPatternMatcher.invertedPaths(allPaths: [nfc, keep], selectedPaths: [nfd]) == [keep]
        )
        #expect(
            SelectionPatternMatcher.invertedPaths(allPaths: [nfd, keep], selectedPaths: [nfc]) == [keep]
        )
    }

    @Test("matchingPaths handles empty, whitespace, and case-insensitive substrings")
    func substringMatching() {
        let items = [
            (name: "Report_Q1.pdf", path: "/tmp/Report_Q1.pdf"),
            (name: "notes.md", path: "/tmp/notes.md"),
            (name: "FINAL_REPORT.txt", path: "/tmp/FINAL_REPORT.txt"),
        ]
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "") == [])
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "   \t  ") == [])
        #expect(
            SelectionPatternMatcher.matchingPaths(in: items, pattern: "report")
                == ["/tmp/Report_Q1.pdf", "/tmp/FINAL_REPORT.txt"]
        )
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "missing") == [])
    }

    @Test("matchingPaths supports * and ? globs and collapses repeated wildcards")
    func globMatching() {
        let items = [
            (name: "shot-1.jpg", path: "/tmp/shot-1.jpg"),
            (name: "shot-12.jpg", path: "/tmp/shot-12.jpg"),
            (name: "cover.PNG", path: "/tmp/cover.PNG"),
            (name: "banner.png", path: "/tmp/banner.png"),
        ]
        #expect(
            SelectionPatternMatcher.matchingPaths(in: items, pattern: "*.png")
                == ["/tmp/cover.PNG", "/tmp/banner.png"]
        )
        #expect(
            SelectionPatternMatcher.matchingPaths(in: items, pattern: "shot-?.jpg")
                == ["/tmp/shot-1.jpg"]
        )
        #expect(
            SelectionPatternMatcher.matchingPaths(in: items, pattern: "***shot***.jpg")
                == ["/tmp/shot-1.jpg", "/tmp/shot-12.jpg"]
        )
    }

    @Test("matchingPaths escapes regex metacharacters safely")
    func regexMetacharacters() {
        let items = [
            (name: "file(1).txt", path: "/tmp/file(1).txt"),
            (name: "file1.txt", path: "/tmp/file1.txt"),
            (name: "a+b.md", path: "/tmp/a+b.md"),
            (name: "aaab.md", path: "/tmp/aaab.md"),
            (name: "[draft]-notes.md", path: "/tmp/[draft]-notes.md"),
            (name: "draft-notes.md", path: "/tmp/draft-notes.md"),
            (name: "price$10.csv", path: "/tmp/price$10.csv"),
        ]
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "file(1).txt") == ["/tmp/file(1).txt"])
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "a+b.md") == ["/tmp/a+b.md"])
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "[draft]*") == ["/tmp/[draft]-notes.md"])
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "price$10.*") == ["/tmp/price$10.csv"])
    }

    @Test("matchingPaths normalizes Korean NFC and NFD filenames")
    func koreanFilenameMatching() {
        let nfdName = "분기보고서_최종.pdf".decomposedStringWithCanonicalMapping
        let nfcQuery = "보고서".precomposedStringWithCanonicalMapping
        let nfdGlob = "*최종.pdf".decomposedStringWithCanonicalMapping
        let items = [
            (name: nfdName, path: "/tmp/\(nfdName)"),
            (name: "회의록.md", path: "/tmp/회의록.md"),
        ]
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: nfcQuery) == ["/tmp/\(nfdName)"])
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: nfdGlob) == ["/tmp/\(nfdName)"])
        #expect(SelectionPatternMatcher.matchingPaths(in: items, pattern: "없는파일") == [])
    }
}
