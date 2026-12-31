import Foundation
import Testing
@testable import FmgrCore

@Suite("SyncNavigationPlanner")
struct SyncNavigationPlannerTests {
    private func mirror(_ old: String, _ new: String, other: String, existing: [String]) -> String? {
        SyncNavigationPlanner.mirrorDestination(from: old, to: new, otherPanePath: other) { existing.contains($0) }
    }

    @Test("Entering a direct child or nested subpath mirrors it")
    func entering() {
        #expect(mirror("/w/a", "/w/a/src", other: "/w/b", existing: ["/w/b/src"]) == "/w/b/src")
        #expect(mirror("/w/a", "/w/a/src/ui", other: "/w/b", existing: ["/w/b/src/ui"]) == "/w/b/src/ui")
        #expect(mirror("/", "/src", other: "/w/b", existing: ["/w/b/src"]) == "/w/b/src")
        #expect(mirror("/w/a", "/w/a/src", other: "/", existing: ["/src"]) == "/src")
    }

    @Test("NFC and NFD spellings of a name match")
    func unicode() {
        let nfc = "자료".precomposedStringWithCanonicalMapping, nfd = "자료".decomposedStringWithCanonicalMapping
        #expect(Array(nfc.utf8) != Array(nfd.utf8))
        #expect(mirror("/w/\(nfc)", "/w/\(nfd)/src", other: "/w/b", existing: ["/w/b/src"]) == "/w/b/src")
        #expect(mirror("/w/a/\(nfc)", "/w/a", other: "/w/b/\(nfd)", existing: ["/w/b"]) == "/w/b")
    }

    @Test("Going up mirrors only when the other pane is in the same subfolder")
    func goingUp() {
        #expect(mirror("/w/a/src", "/w/a", other: "/w/b/src", existing: ["/w/b"]) == "/w/b")
        #expect(mirror("/w/a/src/ui", "/w/a", other: "/w/b/src/ui", existing: ["/w/b"]) == "/w/b")
        #expect(mirror("/w/a/src", "/w/a", other: "/w/b/docs", existing: ["/w/b"]) == nil)
        #expect(mirror("/w/a/src/ui", "/w/a", other: "/w/b/docs/ui", existing: ["/w/b"]) == nil)
        #expect(mirror("/w/a/src/ui", "/w/a", other: "/ui", existing: ["/"]) == nil)
        #expect(mirror("/src", "/", other: "/src", existing: ["/"]) == "/")
    }

    @Test("Unrelated jumps, siblings, and the same path never mirror")
    func unrelated() {
        let all: (String) -> Bool = { _ in true }
        for (old, new) in [("/w/a", "/x/y"), ("/w/a", "/w/b"), ("/w/a", "/w/a"), ("/w/a", "/w/a/"), ("/tmp/a", "/tmp/ab"), ("/tmp/ab", "/tmp/a"), ("/tmp/a", "/tmp/ab/c")] {
            #expect(SyncNavigationPlanner.plan(from: old, to: new, otherPanePath: "/w/b", exists: all) == .unrelated, "\(old) → \(new)")
        }
    }

    @Test("A missing folder is reported apart from an unrelated jump")
    func missing() {
        #expect(mirror("/w/a", "/w/a/src", other: "/w/b", existing: []) == nil)
        #expect(SyncNavigationPlanner.plan(from: "/w/a", to: "/w/a/src", otherPanePath: "/w/b") { _ in false } == .noMatch)
        #expect(SyncNavigationPlanner.plan(from: "/w/a/src", to: "/w/a", otherPanePath: "/w/b/docs") { _ in true } == .noMatch)
    }
}

@MainActor
@Suite("Sync Navigation session")
struct SyncNavigationSessionTests {
    /// `a` and `b` share `src/ui`; only `a` has `extra`, and `b/notes` is a file.
    private func withPanes(split: Bool = true, _ body: (SessionController, String) throws -> Void) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-syncnav-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        for path in ["a/src/ui", "a/extra", "a/notes", "b/src/ui"] {
            try fm.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        try Data().write(to: root.appendingPathComponent("b/notes"))
        let base = DirectoryHistory.normalize(root.path)
        let ws = WorkspaceState(
            name: "Test", leftPane: PaneState(tabs: [TabState(path: "\(base)/a")]), rightPane: PaneState(tabs: [TabState(path: "\(base)/b")]),
            splitEnabled: split, splitRatio: 0.5, activePane: .left, pinnedFolders: []
        )
        let snapshot = SessionSnapshot(workspaces: [ws], activeWorkspaceID: ws.id)
        try body(SessionController(snapshot: snapshot, store: nil, persistsToDisk: false), base)
    }

    private func paths(_ session: SessionController, _ base: String) -> [String] {
        [PaneSide.left, .right].map { String((session.activeTab(in: $0)?.currentPath ?? "").dropFirst(base.count + 1)) }
    }

    @Test("Off by default; when on, entering, Back, Forward, and going up move both panes once")
    func mirrorsBothWays() throws {
        try withPanes { session, base in
            session.navigate(to: "\(base)/a/src")
            #expect(paths(session, base) == ["a/src", "b"])
            session.goUp()
            session.toggleSyncNavigation()
            session.navigate(to: "\(base)/a/src/ui")
            #expect(paths(session, base) == ["a/src/ui", "b/src/ui"])
            session.goBack()
            #expect(paths(session, base) == ["a", "b"])
            session.goForward()
            session.goUp()
            #expect(paths(session, base) == ["a/src", "b/src"])
            #expect(session.activeTab(in: .right)?.selectedPath == "\(base)/b/src/ui")
            session.setActivePane(.right)
            session.goUp()
            #expect(paths(session, base) == ["a", "b"])
            #expect(session.activeTab(in: .right)?.history.entries.count == 6)
        }
    }

    @Test("A missing folder or a file keeps the other pane and reports it")
    func mismatch() throws {
        try withPanes { session, base in
            var reported: [PaneSide] = []
            session.onSyncNavigationMismatch = { reported.append($0) }
            session.toggleSyncNavigation()
            for name in ["extra", "notes"] {
                session.navigate(to: "\(base)/a/\(name)")
                #expect(paths(session, base) == ["a/\(name)", "b"])
                session.navigate(to: "\(base)/a", syncsOtherPane: false)
            }
            #expect(reported == [.right, .right])
        }
    }

    @Test("Shortcuts and moves of the inactive pane do not mirror")
    func ignoresJumps() throws {
        try withPanes { session, base in
            session.toggleSyncNavigation()
            session.openLocationFromShortcut(path: "\(base)/a/src")
            #expect(paths(session, base) == ["a/src", "b"])
            session.navigate(to: "\(base)/b/src/ui", in: .right)
            #expect(paths(session, base) == ["a/src", "b/src/ui"])
        }
    }

    @Test("Closing the split pauses it, and new windows start with it off")
    func pausesWithoutSplit() throws {
        try withPanes { session, base in
            session.toggleSyncNavigation()
            session.setSplitEnabled(false)
            session.toggleSyncNavigation()
            session.navigate(to: "\(base)/a/src")
            #expect(paths(session, base) == ["a/src", "b"])
            #expect(session.isSyncNavigationEnabled)
            #expect(!session.makeDetachedCopy().isSyncNavigationEnabled)
        }
    }
}
