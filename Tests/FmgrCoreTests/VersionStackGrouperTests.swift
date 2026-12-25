import Foundation
import Testing
@testable import FmgrCore

@Suite("VersionStackGrouper and VisitHistory.clear")
struct VersionStackGrouperTests {
    private func entry(_ name: String, isDirectory: Bool = false, modifiedAt: Date? = nil) -> FileEntry {
        FileEntry(
            url: URL(fileURLWithPath: "/tmp/demo/\(name)"),
            name: name,
            isDirectory: isDirectory,
            modifiedAt: modifiedAt
        )
    }

    @Test("parses versioned filenames and rejects standalone v01, folders, lock files, and unversioned names")
    func parsesValidAndRejectsInvalid() {
        #expect(VersionStackGrouper.parseVersion(for: "report_v01.docx", isTraversableDirectory: false) == ParsedVersion(key: VersionKey(base: "report", ext: "docx"), version: 1))
        #expect(VersionStackGrouper.parseVersion(for: "report-v2.docx", isTraversableDirectory: false) == ParsedVersion(key: VersionKey(base: "report", ext: "docx"), version: 2))
        #expect(VersionStackGrouper.parseVersion(for: "deck v10.pptx", isTraversableDirectory: false) == ParsedVersion(key: VersionKey(base: "deck", ext: "pptx"), version: 10))
        #expect(VersionStackGrouper.parseVersion(for: "v01.md", isTraversableDirectory: false) == nil)
        #expect(VersionStackGrouper.parseVersion(for: "report_v01", isTraversableDirectory: true) == nil)
        #expect(VersionStackGrouper.parseVersion(for: "~$report_v01.docx", isTraversableDirectory: false) == nil)
        #expect(VersionStackGrouper.parseVersion(for: "notes.md", isTraversableDirectory: false) == nil)
    }

    @Test("folds older versions numerically, handles NFC/NFD, tie-breaks by date, and respects expandedKeys")
    func foldingSemantics() {
        let t1 = Date(timeIntervalSince1970: 100)
        let t2 = Date(timeIntervalSince1970: 200)
        let v1NFC = "보고서_v1.docx".precomposedStringWithCanonicalMapping
        let v2NFD = "보고서_v2.docx".decomposedStringWithCanonicalMapping
        let v10 = "보고서_v10.docx".precomposedStringWithCanonicalMapping

        let items = [
            entry("solo_v1.txt"),
            entry(v1NFC, modifiedAt: t1),
            entry(v2NFD, modifiedAt: t2),
            entry(v10, modifiedAt: t1),
            entry("notes.md"),
            entry("spec-v2.md", modifiedAt: t1),
            entry("spec_v2.md", modifiedAt: t2),
        ]

        let unfolded = VersionStackGrouper.fold(items, foldOlderVersions: false)
        #expect(unfolded.visibleEntries.count == items.count)
        #expect(unfolded.totalFoldedCount == 0)

        let folded = VersionStackGrouper.fold(items, foldOlderVersions: true)
        #expect(folded.visibleEntries.map(\.name) == ["solo_v1.txt", v10, "notes.md", "spec_v2.md"])
        #expect(folded.foldedCountByPath[VersionStackGrouper.canonicalPathKey("/tmp/demo/\(v10)")] == 2)
        #expect(folded.foldedCountByPath[VersionStackGrouper.canonicalPathKey("/tmp/demo/spec_v2.md")] == 1)
        #expect(folded.totalFoldedCount == 3)

        let koKey = VersionKey(base: "보고서".precomposedStringWithCanonicalMapping.lowercased(), ext: "docx")
        let expanded = VersionStackGrouper.fold(items, foldOlderVersions: true, expandedKeys: [koKey])
        #expect(expanded.visibleEntries.count == 6)
        #expect(expanded.totalFoldedCount == 1)
        #expect(expanded.expandedPaths.contains(VersionStackGrouper.canonicalPathKey("/tmp/demo/\(v10)")))
        #expect(!expanded.expandedPaths.contains(VersionStackGrouper.canonicalPathKey("/tmp/demo/spec_v2.md")))
    }

    @Test("GridThumbnailKey changes when modifiedAt or size changes at the same path")
    func thumbnailCacheKeyInvalidatesOnChange() {
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_000_100)
        let base = GridThumbnailKey.make(path: "/Users/demo/cover.png", modifiedAt: t1, size: 1024)
        let same = GridThumbnailKey.make(path: "/Users/demo/cover.png", modifiedAt: t1, size: 1024)
        let newDate = GridThumbnailKey.make(path: "/Users/demo/cover.png", modifiedAt: t2, size: 1024)
        let newSize = GridThumbnailKey.make(path: "/Users/demo/cover.png", modifiedAt: t1, size: 2048)
        let nilMeta = GridThumbnailKey.make(path: "/Users/demo/cover.png", modifiedAt: nil, size: nil)
        #expect(base == same)
        #expect(base != newDate)
        #expect(base != newSize)
        #expect(base != nilMeta)
    }

    @Test("GridThumbnailKey.aspectFitSize eliminates letterbox gaps for landscape, portrait, square, and invalid sizes")
    func aspectFitSizeCalculations() {
        let box = CGSize(width: 80, height: 72)
        #expect(GridThumbnailKey.aspectFitSize(imageSize: CGSize(width: 320, height: 240), maxBox: box) == CGSize(width: 80, height: 60))
        #expect(GridThumbnailKey.aspectFitSize(imageSize: CGSize(width: 240, height: 320), maxBox: box) == CGSize(width: 54, height: 72))
        #expect(GridThumbnailKey.aspectFitSize(imageSize: CGSize(width: 100, height: 100), maxBox: box) == CGSize(width: 72, height: 72))
        #expect(GridThumbnailKey.aspectFitSize(imageSize: CGSize(width: 0, height: 100), maxBox: box) == box)
        #expect(GridThumbnailKey.aspectFitSize(imageSize: CGSize(width: -10, height: 50), maxBox: box) == box)
    }

    @Test("legacy SessionSnapshot decodes without foldOlderVersions and VisitHistory.clear empties entries")
    @MainActor
    func sessionToggleAndHistoryClear() throws {
        var history = VisitHistory()
        history.recordVisit(path: "/tmp/a")
        history.recordVisit(path: "/tmp/b")
        #expect(history.entries.count == 2)
        history.clear()
        #expect(history.entries.isEmpty)

        let ws = WorkspaceState(
            name: "Main",
            leftPane: PaneState(tabs: [TabState(path: "/tmp")]),
            rightPane: PaneState(tabs: [TabState(path: "/tmp")])
        )
        let snap = SessionSnapshot(workspaces: [ws], activeWorkspaceID: ws.id)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snap)) as! [String: Any]
        json.removeValue(forKey: "foldOlderVersions")
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.foldOlderVersions == nil)

        let controller = SessionController(snapshot: decoded)
        #expect(!controller.isFoldingOlderVersions)
        controller.toggleFoldOlderVersions()
        #expect(controller.isFoldingOlderVersions)
        controller.toggleFoldOlderVersions()
        #expect(!controller.isFoldingOlderVersions)
    }
}
