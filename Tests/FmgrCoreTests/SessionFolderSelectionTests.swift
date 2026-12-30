import Foundation
import Testing
@testable import FmgrCore

@MainActor
@Suite("SessionFolderSelection")
struct SessionFolderSelectionTests {
    private func makeController(at path: String = "/work") -> SessionController {
        let pane = PaneState(tabs: [TabState(path: path)])
        let workspace = WorkspaceState(
            name: "Main", leftPane: pane, rightPane: PaneState(tabs: [TabState(path: path)]),
            splitEnabled: false, splitRatio: 0.5, activePane: .left, pinnedFolders: []
        )
        return SessionController(snapshot: SessionSnapshot(
            workspaces: [workspace], activeWorkspaceID: workspace.id, visitHistory: VisitHistory()
        ))
    }

    private func entries(_ names: [String], in folder: String) -> [FileEntry] {
        names.map { FileEntry(url: URL(fileURLWithPath: "\(folder)/\($0)"), name: $0, isDirectory: false) }
    }

    @Test func backForwardAndJumpRestoreEachFolder() {
        let controller = makeController()
        controller.setSelectedPath("/work/a", in: .left)
        controller.navigate(to: "/work/a")
        #expect(controller.activeTab()?.selectedPath == nil)
        controller.setSelectedPath("/work/a/note.txt", in: .left)

        #expect(controller.goBack() == "/work")
        #expect(controller.activeTab()?.selectedPath == "/work/a")
        #expect(controller.goForward() == "/work/a")
        #expect(controller.activeTab()?.selectedPath == "/work/a/note.txt")
        #expect(controller.jumpTabHistory(to: 0) == "/work")
        #expect(controller.activeTab()?.selectedPath == "/work/a")
        #expect(controller.jumpTabHistory(to: 9) == nil)
        #expect(controller.goBack() == nil)
        #expect(controller.activeTab()?.selectedPath == "/work/a")
    }

    @Test func liveMultiSelectionSurvivesFastBackThroughUnloadedFolder() {
        let controller = makeController()
        var live: [String]? = ["/work/a", "/work/b"]
        controller.liveSelectionProviders[.left] = { tab in tab.currentPath == "/work" ? live : nil }
        controller.navigate(to: "/other")
        controller.goBack()
        #expect(controller.restoredSelection(in: .left) == ["/work/a", "/work/b"])

        // Leaving again before the listing loads must not shrink the memory to one item.
        live = nil
        controller.goForward()
        #expect(controller.restoredSelection(in: .left).isEmpty)
        controller.goBack()
        #expect(controller.restoredSelection(in: .left) == ["/work/a", "/work/b"])

        live = []
        controller.goForward()
        controller.goBack()
        #expect(controller.restoredSelection(in: .left).isEmpty)
        #expect(controller.activeTab()?.selectedPath == nil)
    }

    @Test func goUpSelectsDepartingChildOverMemory() {
        let controller = makeController(at: "/work/child")
        controller.goUp()
        #expect(controller.activeTab()?.currentPath == "/work")
        #expect(controller.activeTab()?.selectedPath == "/work/child")

        controller.setSelectedPath("/work/other", in: .left)
        controller.navigate(to: "/work/child")
        controller.goUp()
        #expect(controller.activeTab()?.selectedPath == "/work/child")
        #expect(controller.restoredSelection(in: .left).isEmpty)
    }

    @Test func explicitTargetReplacesRestoredSelection() {
        let controller = makeController()
        controller.setSelectedPath("/work/a", in: .left)
        controller.navigate(to: "/other")
        controller.goBack()
        controller.setSelectedPath("/work/asked", in: .left)
        #expect(controller.activeTab()?.selectedPath == "/work/asked")
        #expect(controller.restoredSelection(in: .left).isEmpty)

        controller.navigate(to: "/other")
        controller.navigate(to: "/work")
        #expect(controller.activeTab()?.selectedPath == nil)
        #expect(controller.restoredSelection(in: .left).isEmpty)
    }

    @Test func tabsKeepSeparateMemories() {
        let controller = makeController()
        let first = controller.activeTab()!.id
        controller.setSelectedPath("/work/a", in: .left)
        controller.navigate(to: "/other")
        controller.openTab(path: "/work")
        controller.setSelectedPath("/work/b", in: .left)
        controller.navigate(to: "/other")
        controller.goBack()
        #expect(controller.activeTab()?.selectedPath == "/work/b")
        controller.selectTab(id: first, in: .left)
        controller.goBack()
        #expect(controller.activeTab()?.selectedPath == "/work/a")
    }

    @Test func memoryIsNotSavedWithTheSession() throws {
        let controller = makeController()
        controller.setSelectedPath("/work/remembered", in: .left)
        controller.navigate(to: "/other")
        let json = String(decoding: try JSONEncoder().encode(controller.snapshot), as: UTF8.self)
        #expect(!json.contains("remembered"))
    }

    @Test func arrivingRestoresOnlyWhatStillExists() {
        func mode(_ target: String?, _ remembered: [String], sameFolder: Bool = false) -> SelectionRestoreMode {
            SelectionRestorer.mode(
                targetPath: target, liveSelected: [], visibleEntries: entries(["a", "b", "c"], in: "/work"),
                isSameFolder: sameFolder, remembered: remembered
            )
        }
        #expect(mode("/work/a", ["/work/a", "/work/c"]) == .preserveMulti(paths: ["/work/a", "/work/c"]))
        #expect(mode("/work/gone", ["/work/gone", "/work/c"]) == .explicit(path: "/work/c"))
        #expect(mode("/work/gone", ["/work/gone"]) == .explicit(path: nil))
        #expect(mode("/work/b", ["/work/a", "/work/c"]) == .explicit(path: "/work/b"))
        #expect(mode(nil, ["/work/a", "/work/c"], sameFolder: true) == .preserveMulti(paths: []))
    }
}
