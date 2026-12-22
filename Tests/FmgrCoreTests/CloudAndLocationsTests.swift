import Foundation
import Testing
@testable import FmgrCore

@Suite("CloudItemStatus and SystemLocations")
struct CloudAndLocationsTests {
    @Test("detects downloading, cloudOnly, downloaded, and local states")
    func detectCloudStatus() {
        #expect(CloudItemStatus.detect(downloadingStatus: .notDownloaded, isDownloading: true, isDataless: true) == .downloading)
        #expect(CloudItemStatus.detect(downloadingStatus: .notDownloaded, isDownloading: false, isDataless: false) == .cloudOnly)
        #expect(CloudItemStatus.detect(downloadingStatus: nil, isDownloading: false, isDataless: true) == .cloudOnly)
        #expect(CloudItemStatus.detect(downloadingStatus: .downloaded, isDownloading: false, isDataless: false) == .downloaded)
        #expect(CloudItemStatus.detect(downloadingStatus: .current, isDownloading: false, isDataless: false) == .downloaded)
        #expect(CloudItemStatus.detect(downloadingStatus: nil, isDownloading: false, isDataless: false) == .local)
    }

    @Test("strips account and timestamp suffixes from cloud mount names")
    func friendlyCloudNames() {
        #expect(SystemLocations.friendlyCloudName(for: "GoogleDrive-user@example.com") == "Google Drive")
        #expect(SystemLocations.friendlyCloudName(for: "iCloudDrive-iCloudDrive (11-30-26)") == "iCloud Drive")
        #expect(SystemLocations.friendlyCloudName(for: "OneDrive-Org") == "OneDrive")
        #expect(SystemLocations.friendlyCloudName(for: "Dropbox") == "Dropbox")
        #expect(SystemLocations.friendlyCloudName(for: "CustomSync-123") == "CustomSync")
    }

    @Test("discovers logical cloud symlink paths, skips root/hidden entries, and deduplicates titles")
    func discoversLocationsInFakeHome() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("fmgr-loc-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let home = root.appendingPathComponent("home", isDirectory: true)
        let cloud = home.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        let volumes = root.appendingPathComponent("Volumes", isDirectory: true)
        let driveA = cloud.appendingPathComponent("GoogleDrive-alpha@example.com", isDirectory: true)
        let driveB = cloud.appendingPathComponent("GoogleDrive-beta@example.com", isDirectory: true)
        let hiddenCloud = cloud.appendingPathComponent(".hidden", isDirectory: true)
        let extDisk = volumes.appendingPathComponent("BackupDrive", isDirectory: true)
        let recovery = volumes.appendingPathComponent("Recovery", isDirectory: true)
        let hiddenVol = volumes.appendingPathComponent(".timemachine", isDirectory: true)

        for dir in [driveA, driveB, hiddenCloud, extDisk, recovery, hiddenVol] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let homeLink = home.appendingPathComponent("Google Drive", isDirectory: false)
        try fm.createSymbolicLink(atPath: homeLink.path, withDestinationPath: driveA.path)
        let rootLink = volumes.appendingPathComponent("Macintosh HD", isDirectory: false)
        try fm.createSymbolicLink(atPath: rootLink.path, withDestinationPath: "/")

        let found = SystemLocations.discover(
            homeDirectory: home,
            volumesDirectory: volumes,
            cloudStorageDirectory: cloud
        )

        #expect(found.count == 3)
        #expect(found[0] == SystemLocation(title: "Google Drive", path: DirectoryHistory.normalize(homeLink.path), symbol: "icloud"))
        #expect(found[1] == SystemLocation(title: "Google Drive (2)", path: DirectoryHistory.normalize(driveB.path), symbol: "icloud"))
        #expect(found[2].title == "BackupDrive")
        #expect(found[2].path == DirectoryHistory.normalize(extDisk.path))
    }

    @Test("legacy SessionSnapshot decodes without isLocationsCollapsed and toggles cleanly")
    @MainActor
    func locationsCollapseDefaultsAndPersists() throws {
        let ws = WorkspaceState(
            name: "Main",
            leftPane: PaneState(tabs: [TabState(path: "/tmp")]),
            rightPane: PaneState(tabs: [TabState(path: "/tmp")])
        )
        let snap = SessionSnapshot(workspaces: [ws], activeWorkspaceID: ws.id)
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snap)) as! [String: Any]
        json.removeValue(forKey: "isLocationsCollapsed")
        let decoded = try JSONDecoder().decode(SessionSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.isLocationsCollapsed == nil)

        let controller = SessionController(snapshot: decoded)
        #expect(controller.isLocationsCollapsed == false)
        controller.toggleLocationsCollapsed()
        #expect(controller.isLocationsCollapsed == true)
        controller.toggleLocationsCollapsed()
        #expect(controller.isLocationsCollapsed == false)
    }
}
