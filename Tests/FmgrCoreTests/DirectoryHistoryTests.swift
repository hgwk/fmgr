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

    @Test func capsHistoryByDroppingOldestEntries() {
        var history = DirectoryHistory(initialPath: "/start")
        for i in 1...(DirectoryHistory.maxEntries + 20) { history.visit("/p\(i)") }
        #expect(history.entries.count == DirectoryHistory.maxEntries)
        #expect(history.entries.first == "/p21")
        #expect(history.currentPath == "/p120")
        #expect(history.index == DirectoryHistory.maxEntries - 1)
        #expect(history.goBack() == "/p119")
    }

    @Test func decodingRepairsCorruptIndexAndOversizedHistory() throws {
        func decode(_ json: String) throws -> DirectoryHistory {
            try JSONDecoder().decode(DirectoryHistory.self, from: Data(json.utf8))
        }
        #expect(try decode(#"{"entries":["/a","/b"],"index":9}"#).currentPath == "/b")
        #expect(try decode(#"{"entries":["/a","/b"],"index":-3}"#).currentPath == "/a")
        #expect(try decode(#"{"entries":[],"index":0}"#).currentPath == DirectoryHistory.normalize(NSHomeDirectory()))

        let paths = (0..<150).map { "\"/p\($0)\"" }.joined(separator: ",")
        for index in [0, 30, 149] {
            let history = try decode("{\"entries\":[\(paths)],\"index\":\(index)}")
            #expect(history.entries.count == DirectoryHistory.maxEntries)
            #expect(history.currentPath == "/p\(index)")
        }

        var original = DirectoryHistory(initialPath: "/a")
        original.visit("/b")
        original.goBack()
        #expect(try JSONDecoder().decode(DirectoryHistory.self, from: JSONEncoder().encode(original)) == original)
    }
}
