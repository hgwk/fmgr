import Foundation
import Testing
@testable import FmgrCore

@MainActor
struct MultiWindowSessionTests {
    @Test func detachedSessionNeverWritesStoreAndLeavesPrimaryUntouched() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-multiwin-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let alpha = root.appendingPathComponent("alpha").path
        let beta = root.appendingPathComponent("beta").path
        let storeURL = root.appendingPathComponent("session.json")
        let store = SessionStore(fileURL: storeURL)

        let primary = SessionController(store: store, homePath: alpha, saveDebounceSeconds: 0.01)
        primary.saveNow()
        let before = try Data(contentsOf: storeURL)

        let secondary = primary.makeDetachedCopy(initialPath: alpha)
        #expect(!secondary.persistsToDisk)

        // Mutate secondary aggressively: navigate, split, open tab, bookmark, toggle flags.
        secondary.navigate(to: beta)
        secondary.openTab(path: root.path)
        secondary.setSplitEnabled(true)
        secondary.togglePinFolder(beta)
        secondary.toggleShowHidden()
        secondary.toggleFoldSidecars()
        secondary.scheduleSave()
        secondary.saveNow()

        let after = try Data(contentsOf: storeURL)
        #expect(after == before)
        #expect(primary.activeTab()?.currentPath == DirectoryHistory.normalize(alpha))
        #expect(!primary.activeWorkspace.splitEnabled)
        #expect(!primary.isFolderPinned(beta))
    }

    @Test func explicitNonPersistingSessionSkipsSaveEvenWhenStoreProvided() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-nopersist-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let storeURL = root.appendingPathComponent("session.json")
        let store = SessionStore(fileURL: storeURL)
        let session = SessionController(store: store, homePath: root.path, saveDebounceSeconds: 0.01, persistsToDisk: false)
        session.navigate(to: "/tmp")
        session.saveNow()
        #expect(!fm.fileExists(atPath: storeURL.path))
    }
}
