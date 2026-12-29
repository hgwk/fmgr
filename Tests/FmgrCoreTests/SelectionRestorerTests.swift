import Foundation
import Testing
@testable import FmgrCore

@Suite("SelectionRestorer")
struct SelectionRestorerTests {
    private func entries(_ names: [String], in folder: String = "/dir") -> [FileEntry] {
        names.map { FileEntry(url: URL(fileURLWithPath: "\(folder)/\($0)"), name: $0, isDirectory: false) }
    }

    @Test("empty previous selection and fully deleted selection restore nothing")
    func emptyAndAllDeleted() {
        let visible = entries(["a", "b"])
        #expect(SelectionRestorer.survivingPaths(previousSelected: [], visibleEntries: visible).isEmpty)
        #expect(SelectionRestorer.survivingPaths(previousSelected: ["/dir/x", "/dir/y"], visibleEntries: visible).isEmpty)
        #expect(SelectionRestorer.survivingPaths(previousSelected: ["/other/a"], visibleEntries: visible).isEmpty)
    }

    @Test("survivors follow display order, drop hidden entries, and are deduplicated")
    func partialSurvivalOrderAndDedup() {
        let survivors = SelectionRestorer.survivingPaths(
            previousSelected: ["/dir/c", "/dir/a", "/dir/hidden", "/dir/a", "/dir/c/"],
            visibleEntries: entries(["a", "b", "c", "a"])
        )
        #expect(survivors == ["/dir/a", "/dir/c"])
    }

    @Test("Korean NFC and NFD spellings are the same item")
    func koreanNormalization() {
        let nfc = "보고서.txt".precomposedStringWithCanonicalMapping
        let nfd = "보고서.txt".decomposedStringWithCanonicalMapping
        for (selected, shown) in [(nfc, nfd), (nfd, nfc)] {
            let visible = entries([shown])
            let survivors = SelectionRestorer.survivingPaths(previousSelected: ["/dir/\(selected)"], visibleEntries: visible)
            #expect(survivors == visible.map(\.path))
        }
    }

    @Test("same-folder reload keeps a multi-selection when the stored path belongs to it")
    func preservesLiveSelection() {
        let live = ["/dir/a", "/dir/b", "/dir/c"]
        #expect(SelectionRestorer.mode(targetPath: "/dir/a", liveSelected: live, visibleEntries: entries(["a", "b", "c", "new"]), isSameFolder: true)
            == .preserveMulti(paths: live))
        #expect(SelectionRestorer.mode(targetPath: "/dir/a", liveSelected: live, visibleEntries: entries(["b", "c"]), isSameFolder: true)
            == .preserveMulti(paths: ["/dir/b", "/dir/c"]))
        #expect(SelectionRestorer.mode(targetPath: nil, liveSelected: [], visibleEntries: entries(["a"]), isSameFolder: true)
            == .preserveMulti(paths: []))
    }

    @Test("a new visible target wins, while a hidden target never discards the live selection")
    func explicitTarget() {
        let live = ["/dir/a", "/dir/b"]
        let visible = entries(["a", "b", "pasted"])
        #expect(SelectionRestorer.mode(targetPath: "/dir/pasted", liveSelected: live, visibleEntries: visible, isSameFolder: true)
            == .explicit(path: "/dir/pasted"))
        #expect(SelectionRestorer.mode(targetPath: "/dir/hidden", liveSelected: live, visibleEntries: visible, isSameFolder: true)
            == .preserveMulti(paths: live))
    }

    @Test("another tab or folder never inherits the live selection")
    func differentFolder() {
        let visible = entries(["a", "b"])
        #expect(SelectionRestorer.mode(targetPath: nil, liveSelected: ["/dir/a", "/dir/b"], visibleEntries: visible, isSameFolder: false)
            == .explicit(path: nil))
        #expect(SelectionRestorer.mode(targetPath: "/dir/b", liveSelected: ["/dir/a", "/dir/b"], visibleEntries: visible, isSameFolder: false)
            == .explicit(path: "/dir/b"))

        let tab = TabState(path: "/dir")
        let context = SelectionContext(tab: tab)
        #expect(context.isSameFolder(as: SelectionContext(tab: tab, folder: "/dir/")))
        #expect(!context.isSameFolder(as: SelectionContext(tab: tab, folder: "/other")))
        #expect(!context.isSameFolder(as: SelectionContext(tab: TabState(path: "/dir"))))
        #expect(!context.isSameFolder(as: nil))
    }

    @Test("anchor moves only when it leaves a selection that still has survivors")
    func anchorReplacement() {
        let live = ["/dir/a", "/dir/b"]
        #expect(SelectionRestorer.replacementAnchor(current: "/dir/a", liveSelected: live, surviving: ["/dir/b"]) == "/dir/b")
        #expect(SelectionRestorer.replacementAnchor(current: "/dir/a", liveSelected: live, surviving: live) == nil)
        #expect(SelectionRestorer.replacementAnchor(current: "/dir/a", liveSelected: live, surviving: []) == nil)
        #expect(SelectionRestorer.replacementAnchor(current: "/up/child", liveSelected: live, surviving: ["/dir/b"]) == nil)
    }
}
