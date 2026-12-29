import Foundation
import Testing
@testable import FmgrCore

@Suite("RelativePathFormatter")
struct RelativePathFormatterTests {
    @Test("formats direct child, nested child, and equal path")
    func basicRelativePaths() {
        #expect(RelativePathFormatter.relativePath(for: "/Users/demo/app/README.md", base: "/Users/demo/app") == "README.md")
        #expect(RelativePathFormatter.relativePath(for: "/Users/demo/app/Sources/main.swift", base: "/Users/demo/app/") == "Sources/main.swift")
        #expect(RelativePathFormatter.relativePath(for: "/Users/demo/app", base: "/Users/demo/app/") == ".")
    }

    @Test("enforces strict path boundaries")
    func pathBoundarySafety() {
        #expect(RelativePathFormatter.relativePath(for: "/foo/bar2/file.txt", base: "/foo/bar") == nil)
        #expect(RelativePathFormatter.relativePath(for: "/foo/bar-extra", base: "/foo/bar") == nil)
    }

    @Test("handles allowParentTraversal cleanly for shared and disjoint roots")
    func parentTraversal() {
        #expect(RelativePathFormatter.relativePath(for: "/a/b/c", base: "/a/d", allowParentTraversal: false) == nil)
        #expect(RelativePathFormatter.relativePath(for: "/a/b/c", base: "/a/d", allowParentTraversal: true) == "../b/c")
        #expect(RelativePathFormatter.relativePath(for: "/a/b/c", base: "/a/d/e", allowParentTraversal: true) == "../../b/c")
        #expect(RelativePathFormatter.relativePath(for: "/x/y", base: "/z/w", allowParentTraversal: true) == nil)
    }

    @Test("deepest matching bookmark wins over shallower ancestor bookmark")
    func deepestBookmarkWins() {
        let formatted = RelativePathFormatter.formatSelection(
            paths: ["/Users/demo/Projects/app/src/index.ts", "/Users/demo/Projects/app/package.json"],
            bookmarks: ["/Users/demo/Projects", "/Users/demo/Projects/app"],
            otherPanePath: "/Users/demo/Projects/app/src",
            currentFolder: "/Users/demo/Projects/app"
        )
        #expect(formatted.baseLabel == "app")
        #expect(formatted.text == "src/index.ts\npackage.json")
    }

    @Test("falls back to otherPanePath then currentFolder when no bookmark matches")
    func otherPaneAndCurrentFolderFallback() {
        let viaOther = RelativePathFormatter.formatSelection(
            paths: ["/tmp/work/sub/file.txt"],
            bookmarks: ["/Users/demo/Docs"],
            otherPanePath: "/tmp/work",
            currentFolder: "/tmp/work/sub"
        )
        #expect(viaOther.baseLabel == "work")
        #expect(viaOther.text == "sub/file.txt")

        let viaCurrent = RelativePathFormatter.formatSelection(
            paths: ["/tmp/solo/notes.md"],
            bookmarks: ["/Users/demo/Docs"],
            otherPanePath: "/tmp/elsewhere",
            currentFolder: "/tmp/solo"
        )
        #expect(viaCurrent.baseLabel == "solo")
        #expect(viaCurrent.text == "notes.md")
    }

    @Test("mixed roots without shared bookmark fall back to absolute NFC paths")
    func mixedRootsFallback() {
        let formatted = RelativePathFormatter.formatSelection(
            paths: ["/alpha/one.txt", "/beta/two.txt"],
            bookmarks: ["/alpha", "/beta"],
            otherPanePath: "/gamma",
            currentFolder: "/alpha"
        )
        #expect(formatted.baseLabel == nil)
        #expect(formatted.text == "/alpha/one.txt\n/beta/two.txt")
    }

    @Test("normalizes Korean NFC and NFD paths consistently")
    func koreanNormalization() {
        let nfcBase = "/Users/demo/프로젝트/분기보고서".precomposedStringWithCanonicalMapping
        let nfdFile = "/Users/demo/프로젝트/분기보고서/초안.md".decomposedStringWithCanonicalMapping
        #expect(RelativePathFormatter.relativePath(for: nfdFile, base: nfcBase) == "초안.md".precomposedStringWithCanonicalMapping)

        let formatted = RelativePathFormatter.formatSelection(
            paths: [nfdFile],
            bookmarks: [nfcBase]
        )
        #expect(formatted.baseLabel == "분기보고서".precomposedStringWithCanonicalMapping)
        #expect(formatted.text == "초안.md".precomposedStringWithCanonicalMapping)
    }
}
