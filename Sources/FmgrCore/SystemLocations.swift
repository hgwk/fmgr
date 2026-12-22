import Foundation

public struct SystemLocation: Equatable, Sendable {
    public let title: String
    public let path: String
    public let symbol: String

    public init(title: String, path: String, symbol: String) {
        self.title = title
        self.path = path
        self.symbol = symbol
    }
}

public enum SystemLocations {
    private static let ignoredSystemVolumeNames: Set<String> = [
        "Recovery", "Preboot", "VM", "Update",
    ]

    public static func friendlyCloudName(for folderName: String) -> String {
        if folderName.hasPrefix("GoogleDrive-") || folderName == "GoogleDrive" {
            return "Google Drive"
        }
        if folderName.hasPrefix("iCloudDrive-") || folderName == "iCloudDrive" {
            return "iCloud Drive"
        }
        if folderName.hasPrefix("Dropbox") {
            return "Dropbox"
        }
        if folderName.hasPrefix("OneDrive") {
            return "OneDrive"
        }
        if let dash = folderName.firstIndex(of: "-"), dash > folderName.startIndex {
            return String(folderName[..<dash])
        }
        return folderName
    }

    public static func discover(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        volumesDirectory: URL = URL(fileURLWithPath: "/Volumes"),
        cloudStorageDirectory: URL? = nil
    ) -> [SystemLocation] {
        let fm = FileManager.default
        let cloudDir = cloudStorageDirectory
            ?? homeDirectory.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        var results: [SystemLocation] = []
        results.append(contentsOf: discoverCloudMounts(homeDirectory: homeDirectory, cloudStorageDirectory: cloudDir, fm: fm))
        results.append(contentsOf: discoverVolumes(volumesDirectory: volumesDirectory, fm: fm))
        return results
    }

    private static func discoverCloudMounts(
        homeDirectory: URL,
        cloudStorageDirectory: URL,
        fm: FileManager
    ) -> [SystemLocation] {
        guard let entries = try? fm.contentsOfDirectory(
            at: cloudStorageDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let symlinkMap = homeSymlinkTargets(in: homeDirectory, fm: fm)
        var baseCounts: [String: Int] = [:]
        var mounts: [SystemLocation] = []

        let sorted = entries.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        for url in sorted {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let logicalURL = cloudStorageDirectory.appendingPathComponent(url.lastPathComponent)
            let resolvedKey = url.resolvingSymlinksInPath().standardizedFileURL.path
            let logicalPath = symlinkMap[resolvedKey] ?? DirectoryHistory.normalize(logicalURL.path)
            let base = friendlyCloudName(for: url.lastPathComponent)
            let count = (baseCounts[base] ?? 0) + 1
            baseCounts[base] = count
            let title = count == 1 ? base : "\(base) (\(count))"
            mounts.append(SystemLocation(title: title, path: logicalPath, symbol: "icloud"))
        }
        return mounts
    }

    private static func homeSymlinkTargets(in homeDirectory: URL, fm: FileManager) -> [String: String] {
        guard let items = try? fm.contentsOfDirectory(
            at: homeDirectory,
            includingPropertiesForKeys: [.isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }
        var map: [String: String] = [:]
        let sorted = items.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        for url in sorted {
            guard (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil else { continue }
            let logicalURL = homeDirectory.appendingPathComponent(url.lastPathComponent)
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
            if map[resolved] == nil {
                map[resolved] = DirectoryHistory.normalize(logicalURL.path)
            }
        }
        return map
    }

    private static func discoverVolumes(volumesDirectory: URL, fm: FileManager) -> [SystemLocation] {
        let keys: [URLResourceKey] = [
            .isDirectoryKey,
            .isHiddenKey,
            .volumeIsRootFileSystemKey,
            .volumeIsBrowsableKey,
            .volumeIsInternalKey,
            .volumeNameKey,
        ]
        guard let entries = try? fm.contentsOfDirectory(
            at: volumesDirectory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let isSystemVolumesDir = volumesDirectory.standardizedFileURL.path == "/Volumes"
        let sorted = entries.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        var volumes: [SystemLocation] = []
        for url in sorted {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || ignoredSystemVolumeNames.contains(name) { continue }
            let resolvedPath = url.resolvingSymlinksInPath().standardizedFileURL.path
            if resolvedPath == "/" { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isHidden == true { continue }
            if isSystemVolumesDir {
                if values?.volumeIsRootFileSystem == true { continue }
                if values?.volumeIsBrowsable == false { continue }
            }
            let title = isSystemVolumesDir
                ? ((values?.volumeName).flatMap { $0.isEmpty ? nil : $0 } ?? name)
                : name
            let logicalURL = volumesDirectory.appendingPathComponent(name)
            let symbol = (values?.volumeIsInternal == true) ? "internaldrive" : "externaldrive"
            volumes.append(SystemLocation(title: title, path: DirectoryHistory.normalize(logicalURL.path), symbol: symbol))
        }
        return volumes
    }
}
