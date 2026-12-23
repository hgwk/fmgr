import Foundation
import Testing
@testable import FmgrCore

@Suite("SubtreeSearchQuery and RecentDownloads")
struct SubtreeSearchAndDownloadsTests {
    @Test("buildPredicate returns nil when empty and builds safe AND predicates otherwise")
    func buildPredicateVariants() {
        #expect(SubtreeSearchQuery.buildPredicate(options: SubtreeSearchOptions()) == nil)

        let queryOnly = SubtreeSearchQuery.buildPredicate(options: SubtreeSearchOptions(query: "report"))
        #expect(queryOnly != nil)
        #expect(queryOnly?.predicateFormat.contains("kMDItemFSName CONTAINS[cd]") == true)

        let extOnly = SubtreeSearchQuery.buildPredicate(options: SubtreeSearchOptions(fileExtension: " .PDF "))
        #expect(extOnly != nil)
        #expect(extOnly?.predicateFormat.contains("ENDSWITH[cd]") == true)
        #expect(extOnly?.predicateFormat.contains(".pdf") == true)

        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let recencyOnly = SubtreeSearchQuery.buildPredicate(options: SubtreeSearchOptions(recency: .last7Days), now: now)
        #expect(recencyOnly != nil)
        #expect(recencyOnly?.predicateFormat.contains("kMDItemFSContentChangeDate >=") == true)

        let combined = SubtreeSearchQuery.buildPredicate(
            options: SubtreeSearchOptions(query: "notes \"v2\"", fileExtension: "md", recency: .lastDay),
            now: now
        ) as? NSCompoundPredicate
        #expect(combined != nil)
        #expect(combined?.compoundPredicateType == .and)
        #expect(combined?.subpredicates.count == 3)
    }

    @Test("relativePath handles nested subpaths, symlink normalization, NFC/NFD, and root equality")
    func relativePathNormalization() {
        let root = URL(fileURLWithPath: "/private/var/tmp/demo-root")
        let nested = URL(fileURLWithPath: "/var/tmp/demo-root/sub/file.txt")
        #expect(SubtreeSearchQuery.relativePath(of: nested, under: root) == "sub/file.txt")
        #expect(SubtreeSearchQuery.relativePath(of: root, under: root) == ".")

        let nfcRoot = URL(fileURLWithPath: "/Users/demo/프로젝트".precomposedStringWithCanonicalMapping)
        let nfdChild = URL(fileURLWithPath: "/Users/demo/프로젝트/문서.pdf".decomposedStringWithCanonicalMapping)
        #expect(SubtreeSearchQuery.relativePath(of: nfdChild, under: nfcRoot) == "문서.pdf")
    }

    @Test("RecentDownloads.list returns newest-first capped at limit and skips dotfiles")
    func recentDownloadsOrderingAndCap() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-downloads-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fm = FileManager.default
        let hidden = tempDir.appendingPathComponent(".DS_Store")
        try Data("x".utf8).write(to: hidden)
        let dotfile = tempDir.appendingPathComponent(".hidden.txt")
        try Data("h".utf8).write(to: dotfile)

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        for i in 1...7 {
            let file = tempDir.appendingPathComponent("file-\(i).txt")
            try Data("item \(i)".utf8).write(to: file)
            try fm.setAttributes([.modificationDate: base.addingTimeInterval(Double(i * 60))], ofItemAtPath: file.path)
        }

        let listed = RecentDownloads.list(in: tempDir, limit: 5)
        #expect(listed.count == 5)
        #expect(listed.map(\.name) == ["file-7.txt", "file-6.txt", "file-5.txt", "file-4.txt", "file-3.txt"])
    }

    @Test("legacy SessionSnapshot defaults isDownloadsCollapsed to true and toggles cleanly")
    @MainActor
    func downloadsCollapsedLegacyDecodeAndToggle() throws {
        let initial = SessionController.defaultSnapshot(homePath: "/Users/demo")
        let encoded = try JSONEncoder().encode(initial)
        var dict = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        dict.removeValue(forKey: "isDownloadsCollapsed")
        let legacyData = try JSONSerialization.data(withJSONObject: dict)
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: legacyData)
        #expect(decoded.isDownloadsCollapsed == nil)

        let controller = SessionController(snapshot: decoded, store: nil, homePath: "/Users/demo")
        #expect(controller.isDownloadsCollapsed == true)
        controller.toggleDownloadsCollapsed()
        #expect(controller.isDownloadsCollapsed == false)
        controller.toggleDownloadsCollapsed()
        #expect(controller.isDownloadsCollapsed == true)
    }
}
