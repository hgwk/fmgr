import Foundation
import Testing
@testable import FmgrCore

@Suite("FolderSelectionMemory")
struct FolderSelectionMemoryTests {
    @Test func recordsPerFolderAndForgetsEmptySelection() {
        var memory = FolderSelectionMemory()
        memory.record(["/dir/a", "/dir/b"], for: "/dir/")
        memory.record(["/other/x"], for: "/other")
        #expect(memory.paths(for: "/dir") == ["/dir/a", "/dir/b"])
        #expect(memory.paths(for: "/other") == ["/other/x"])
        #expect(memory.paths(for: "/unknown").isEmpty)

        memory.record([], for: "/dir")
        #expect(memory.paths(for: "/dir").isEmpty)
        #expect(memory.folderCount == 1)
    }

    @Test func composedAndDecomposedFolderNamesShareOneEntry() {
        let composed = "/dir/\u{D55C}\u{AE00}"
        let decomposed = composed.decomposedStringWithCanonicalMapping
        #expect(Array(composed.utf8) != Array(decomposed.utf8))
        var memory = FolderSelectionMemory()
        memory.record(["/one"], for: decomposed)
        #expect(memory.paths(for: composed) == ["/one"])
        memory.record(["/two"], for: composed)
        #expect(memory.paths(for: decomposed) == ["/two"])
        #expect(memory.folderCount == 1)
    }

    @Test func dropsOldestDepartureAndPromotesRevisited() {
        var memory = FolderSelectionMemory()
        for index in 0..<FolderSelectionMemory.maxFolders { memory.record(["/d\(index)/f"], for: "/d\(index)") }
        memory.record(["/d0/g"], for: "/d0")
        memory.record(["/new/f"], for: "/new")
        #expect(memory.folderCount == FolderSelectionMemory.maxFolders)
        #expect(memory.paths(for: "/d0") == ["/d0/g"])
        #expect(memory.paths(for: "/d1").isEmpty)
        #expect(memory.paths(for: "/d2") == ["/d2/f"])
    }
}
