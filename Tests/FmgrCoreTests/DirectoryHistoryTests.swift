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

    @Test func exposesBackForwardEntriesAndJumpsSafely() {
        var history = DirectoryHistory(initialPath: "/one")
        history.visit("/two")
        history.visit("/three")
        history.visit("/four")

        #expect(history.backEntries.map(\.index) == [2, 1, 0])
        #expect(history.backEntries.map(\.path) == ["/three", "/two", "/one"])
        #expect(history.forwardEntries.isEmpty)

        #expect(history.jump(to: 1) == "/two")
        #expect(history.backEntries.map(\.path) == ["/one"])
        #expect(history.forwardEntries.map(\.index) == [2, 3])
        #expect(history.forwardEntries.map(\.path) == ["/three", "/four"])

        #expect(history.jump(to: 99) == nil)
        #expect(history.jump(to: -1) == nil)
        #expect(history.currentPath == "/two")
    }
}
