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
}
