import Foundation
import Testing
@testable import FmgrCore

struct DirectoryHistoryTests {
    @Test func normalizesPaths() {
        #expect(DirectoryHistory.normalize("/") == "/")
        #expect(DirectoryHistory.normalize("/tmp/alpha///") == "/tmp/alpha")
        #expect(DirectoryHistory.normalize("/tmp/a/../b") == "/tmp/b")
        #expect(DirectoryHistory.parentPath(of: "/") == nil)
        #expect(DirectoryHistory.parentPath(of: "/tmp") == "/")
        #expect(DirectoryHistory.parentPath(of: "/tmp/alpha") == "/tmp")
    }

    @Test func navigatesBackForwardAndTruncatesBranch() {
        var history = DirectoryHistory(initialPath: "/a")
        #expect(!history.canGoBack)
        #expect(!history.canGoForward)

        history.visit("/a/")
        #expect(history.entries == ["/a"])

        history.visit("/b")
        history.visit("/c")
        #expect(history.currentPath == "/c")
        #expect(history.canGoBack)

        #expect(history.goBack() == "/b")
        #expect(history.canGoForward)

        history.visit("/d")
        #expect(history.entries == ["/a", "/b", "/d"])
        #expect(!history.canGoForward)
        #expect(history.goForward() == nil)
        #expect(history.goBack() == "/b")
        #expect(history.goBack() == "/a")
        #expect(history.goBack() == nil)
    }
}
