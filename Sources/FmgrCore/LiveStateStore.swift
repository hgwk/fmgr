import Darwin
import Foundation

public struct LiveStateSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var pid: Int32
    public var workspaceIndex: Int
    public var workspaceName: String
    public var workspaceBadge: String?
    public var splitEnabled: Bool
    public var activePane: PaneSide
    public var leftPath: String?
    public var rightPath: String?
    public var activePath: String?
    public var selectedPaths: [String]
    public var updatedAt: Date

    public init(
        version: Int = LiveStateSnapshot.currentVersion,
        pid: Int32,
        workspaceIndex: Int,
        workspaceName: String,
        workspaceBadge: String?,
        splitEnabled: Bool,
        activePane: PaneSide,
        leftPath: String?,
        rightPath: String?,
        activePath: String?,
        selectedPaths: [String],
        updatedAt: Date = Date()
    ) {
        self.version = version
        self.pid = pid
        self.workspaceIndex = workspaceIndex
        self.workspaceName = workspaceName
        self.workspaceBadge = workspaceBadge
        self.splitEnabled = splitEnabled
        self.activePane = activePane
        self.leftPath = leftPath
        self.rightPath = rightPath
        self.activePath = activePath
        self.selectedPaths = selectedPaths
        self.updatedAt = updatedAt
    }
}

public enum LiveStateStore {
    public static var defaultURL: URL {
        SessionStore.defaultFileURL()
            .deletingLastPathComponent()
            .appendingPathComponent("live-state.json")
    }

    public static func save(_ snapshot: LiveStateSnapshot, to url: URL = defaultURL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    public static func load(from url: URL = defaultURL) -> LiveStateSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(LiveStateSnapshot.self, from: data)
    }

    public static func isProcessAlive(pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    public static func loadIfRunning(from url: URL = defaultURL) -> LiveStateSnapshot? {
        guard let snapshot = load(from: url), isProcessAlive(pid: snapshot.pid) else {
            return nil
        }
        return snapshot
    }

    public static func removeIfOwned(by pid: Int32, at url: URL = defaultURL) {
        guard let snapshot = load(from: url), snapshot.pid == pid else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
