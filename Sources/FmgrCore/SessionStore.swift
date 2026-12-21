import Foundation

public struct SessionStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL = SessionStore.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["FMGR_SESSION_PATH"], !override.isEmpty {
            return URL(fileURLWithPath: DirectoryHistory.normalize(override))
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return support
            .appendingPathComponent("com.hgwk.fmgr", isDirectory: true)
            .appendingPathComponent("session.json")
    }

    public func load() -> SessionSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(SessionSnapshot.self, from: data),
              !snapshot.workspaces.isEmpty else {
            return nil
        }
        return snapshot
    }

    public func save(_ snapshot: SessionSnapshot) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }
}
