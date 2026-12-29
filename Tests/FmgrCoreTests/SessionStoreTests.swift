import Foundation
import Testing
@testable import FmgrCore

struct SessionStoreTests {
    @Test func roundTripsFullSnapshot() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fileURL = tempRoot.appendingPathComponent("nested/session.json")
        let store = SessionStore(fileURL: fileURL)
        #expect(store.load() == nil)

        var tab = TabState(
            path: "/tmp/alpha",
            selectedPath: "/tmp/alpha/readme.md",
            viewMode: .column,
            sortKey: .modifiedDate,
            sortAscending: false,
            showHidden: true,
            isPinned: true
        )
        tab.history.visit("/tmp/beta")

        var history = VisitHistory()
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        history.recordVisit(path: "/tmp/beta", at: now)
        history.recordVisit(path: "/tmp/beta", at: now.addingTimeInterval(60))

        let workspace = WorkspaceState(
            name: "Work",
            leftPane: PaneState(tabs: [tab]),
            rightPane: PaneState(tabs: [TabState(path: "/tmp/gamma")]),
            splitEnabled: true,
            splitRatio: 0.42,
            activePane: .right,
            closedTabs: [ClosedTabRecord(tab: TabState(path: "/tmp/closed"), pane: .left, index: 1)],
            pinnedFolders: ["/tmp/alpha"]
        )
        let snapshot = SessionSnapshot(
            workspaces: [workspace],
            activeWorkspaceID: workspace.id,
            visitHistory: history,
            windowFrame: WindowFrameRecord(x: 100, y: 120, width: 1280, height: 800)
        )

        try store.save(snapshot)
        let loaded = store.load()
        #expect(loaded == snapshot)
    }

    @Test func returnsNilForCorruptJSON() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("fmgr-corrupt-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try Data("{not valid json".utf8).write(to: tempURL)
        let store = SessionStore(fileURL: tempURL)
        #expect(store.load() == nil)
    }

    @Test func viewModeCodableRoundTripsListColumnAndGrid() throws {
        for mode in [ViewMode.list, .column, .grid] {
            let tab = TabState(path: "/Users/demo", viewMode: mode)
            let data = try JSONEncoder().encode(tab)
            let decoded = try JSONDecoder().decode(TabState.self, from: data)
            #expect(decoded.viewMode == mode)
        }
        #expect(ViewMode.allCases == [.list, .column, .grid])
    }

    @Test func loadResultSeparatesMissingFromCorrupt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-result-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))

        guard case .missing = store.loadResult() else { Issue.record("Expected missing"); return }
        try Data("{not valid json".utf8).write(to: store.fileURL)
        guard case .corrupt = store.loadResult() else { Issue.record("Expected corrupt"); return }
        try store.save(SessionController.defaultSnapshot(homePath: root.path))
        guard case .loaded = store.loadResult() else { Issue.record("Expected loaded"); return }
    }

    @Test func movingCorruptFileAsideKeepsEarlierBackups() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-aside-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        try Data("first".utf8).write(to: store.fileURL)
        let first = try store.moveCorruptFileAside(now: now)
        try Data("second".utf8).write(to: store.fileURL)
        let second = try store.moveCorruptFileAside(now: now)

        #expect(first.lastPathComponent == "session.json.corrupt-1750000000")
        #expect(second.lastPathComponent == "session.json.corrupt-1750000000-2")
        #expect(try Data(contentsOf: first) == Data("first".utf8))
        #expect(try Data(contentsOf: second) == Data("second".utf8))
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @MainActor @Test func controllerPreservesCorruptSessionBeforeSavingDefaults() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("fmgr-preserve-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let original = Data("{\"workspaces\": \"from a newer build\"}".utf8)
        try original.write(to: store.fileURL)

        let detached = SessionController(store: store, homePath: root.path, persistsToDisk: false)
        #expect(!detached.persistsToDisk)
        #expect(try Data(contentsOf: store.fileURL) == original)

        let session = SessionController(store: store, homePath: root.path)
        session.saveNow()
        #expect(session.persistsToDisk)
        #expect(store.load() != nil)
        let backups = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix("session.json.corrupt-") }
        #expect(backups.count == 1)
        let backup = try #require(backups.first)
        #expect(try Data(contentsOf: root.appendingPathComponent(backup)) == original)
    }

    @MainActor @Test func controllerStopsSavingWhenCorruptSessionCannotBeMoved() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-locked-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let store = SessionStore(fileURL: root.appendingPathComponent("session.json"))
        let original = Data("{broken".utf8)
        try original.write(to: store.fileURL)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
            try? fm.removeItem(at: root)
        }

        let session = SessionController(store: store, homePath: root.path)
        #expect(!session.persistsToDisk)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        session.saveNow()
        #expect(try Data(contentsOf: store.fileURL) == original)
    }
}
