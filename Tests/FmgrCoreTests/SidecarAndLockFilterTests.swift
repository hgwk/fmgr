import Foundation
import Testing
@testable import FmgrCore

@Suite("SidecarAndLockFilter")
struct SidecarAndLockFilterTests {
    private func entry(_ name: String, isDirectory: Bool = false) -> FileEntry {
        FileEntry(url: URL(fileURLWithPath: "/tmp/demo/\(name)"), name: name, isDirectory: isDirectory)
    }

    @Test("identifies Office lock files and sidecar suffixes")
    func identifiesLockAndSidecarNames() {
        #expect(SidecarAndLockFilter.isOfficeLockFile(name: "~$report.docx"))
        #expect(!SidecarAndLockFilter.isOfficeLockFile(name: "report.docx"))

        #expect(SidecarAndLockFilter.isSidecarFile(name: "~$report.docx"))
        #expect(SidecarAndLockFilter.isSidecarFile(name: "foo.transcript.json"))
        #expect(SidecarAndLockFilter.isSidecarFile(name: "bar.REVIEWS.JSON"))
        #expect(SidecarAndLockFilter.isSidecarFile(name: "baz.release-reuse.json"))
        #expect(SidecarAndLockFilter.isSidecarFile(name: "item.meta.json"))
        #expect(!SidecarAndLockFilter.isSidecarFile(name: "data.json"))
        #expect(!SidecarAndLockFilter.isSidecarFile(name: "report.docx"))
    }

    @Test("officeLockedKeys detects full-name, dropFirst(2), NFC/NFD matches, and survives folding")
    func officeLockDetectionAndFolding() {
        let docAName = "보고서.docx".precomposedStringWithCanonicalMapping
        let lockAName = "~$보고서.docx".decomposedStringWithCanonicalMapping
        let items = [
            entry(docAName),
            entry(lockAName),
            entry("budget.xlsx"),
            entry("~$dget.xlsx"),
            entry("notes.md"),
            entry("clip.transcript.json"),
            entry("deck.pptx"),
        ]

        let locked = SidecarAndLockFilter.officeLockedKeys(in: items)
        #expect(locked.contains(SidecarAndLockFilter.canonicalKey(docAName)))
        #expect(locked.contains(SidecarAndLockFilter.canonicalKey("budget.xlsx")))
        #expect(!locked.contains(SidecarAndLockFilter.canonicalKey("deck.pptx")))

        let folded = SidecarAndLockFilter.filter(items, foldSidecars: true)
        #expect(folded.map(\.name) == [docAName, "budget.xlsx", "notes.md", "deck.pptx"])
        #expect(SidecarAndLockFilter.filter(items, foldSidecars: false).count == items.count)
        #expect(SidecarAndLockFilter.hiddenSidecarCount(in: items) == 3)
        // Lock keys computed before folding remain active on folded view rows.
        #expect(folded.contains { locked.contains(SidecarAndLockFilter.canonicalKey($0.name)) })
    }

    @Test("legacy SessionSnapshot decodes without foldSidecars and toggles cleanly")
    @MainActor
    func sessionSnapshotFoldSidecars() throws {
        let ws = WorkspaceState(
            name: "Main",
            leftPane: PaneState(tabs: [TabState(path: "/tmp")]),
            rightPane: PaneState(tabs: [TabState(path: "/tmp")])
        )
        let snap = SessionSnapshot(workspaces: [ws], activeWorkspaceID: ws.id)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snap)) as! [String: Any]
        json.removeValue(forKey: "foldSidecars")
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.foldSidecars == nil)

        let controller = SessionController(snapshot: decoded)
        #expect(!controller.isFoldingSidecars)
        controller.toggleFoldSidecars()
        #expect(controller.isFoldingSidecars)
        controller.toggleFoldSidecars()
        #expect(!controller.isFoldingSidecars)
    }
}
